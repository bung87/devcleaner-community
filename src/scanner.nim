import std/[os, strutils, times, options]
import nregex, chronicles
import config_types, config_loader, task, utils

logScope:
  topics = "config_scanner"

proc expandPath(path: string): string =
  result = expandTilde(path)

proc isVirtualenv(dir: string, markers: seq[string]): bool =
  if not dirExists(dir):
    return false

  for marker in markers:
    let fullMarker = dir / marker
    if fileExists(fullMarker) or dirExists(fullMarker):
      return true

  return false

proc findVirtualenvs(
  dir: string,
  config: SearchConfig,
  currentLevel: int,
  outDirs: var seq[string]
) =
  let baseName = extractFilename(dir)

  if currentLevel == 0:
    for skip in config.venvSkipAtRoot:
      if baseName == skip:
        return

  if isVirtualenv(dir, config.venvMarkers):
    outDirs.add(dir)
    return

  if currentLevel > config.maxDepth:
    return

  try:
    for kind, path in walkDir(dir):
      if kind == pcDir:
        let name = extractFilename(path)
        if name.startsWith("."):
          if name notin config.venvAllowHidden:
            continue
        findVirtualenvs(path, config, currentLevel + 1, outDirs)
  except:
    discard

proc findRecursiveTargets(
  dir: string,
  config: SearchConfig,
  currentLevel: int,
  outDirs: var seq[string]
) =
  let baseName = extractFilename(dir)

  if baseName in config.skip:
    return

  if config.recursiveSkipHidden and baseName.startsWith("."):
    return

  if baseName == config.recursiveTarget:
    var shouldAdd = true

    if config.recursiveMinAge.isSome:
      try:
        let modTime = getFileInfo(dir).lastWriteTime
        let cutoffTime = getTime() - config.recursiveMinAge.get()
        if modTime >= cutoffTime:
          shouldAdd = false
      except:
        discard

    if shouldAdd:
      outDirs.add(dir)
      return

  if currentLevel > config.maxDepth:
    return

  try:
    for kind, path in walkDir(dir):
      if kind == pcDir:
        let name = extractFilename(path)
        if name.startsWith(".") and config.recursiveSkipHidden:
          continue
        if name in config.skip:
          continue
        findRecursiveTargets(path, config, currentLevel + 1, outDirs)
  except:
    discard

proc findRegexMatches(
  dir: string,
  config: SearchConfig,
  currentLevel: int,
  outDirs: var seq[string],
  pattern: Regex
) =
  if currentLevel > config.maxDepth:
    return

  let baseName = extractFilename(dir)

  if baseName.startsWith("."):
    if baseName notin config.regexSkipHiddenExcept:
      return

  if baseName in config.skip:
    return

  var m: RegexMatch
  if nregex.find(dir, pattern, m):
    outDirs.add(dir)
    return

  try:
    for kind, path in walkDir(dir):
      if kind == pcDir:
        findRegexMatches(path, config, currentLevel + 1, outDirs, pattern)
  except:
    discard

proc getStaticDirs(config: SearchConfig): seq[string] =
  result = @[]

  for dir in config.staticDirs:
    let expanded = expandPath(dir)
    if dirExists(expanded):
      result.add(expanded)

  for dyn in config.dynamicDirs:
    let base = expandPath(dyn.base)
    if not dirExists(base):
      continue

    try:
      for kind, path in walkDir(base):
        if kind == pcDir:
          if dyn.subdir.isSome:
            let subdirPath = path / dyn.subdir.get()
            if dirExists(subdirPath):
              result.add(subdirPath)
          elif dyn.pattern.isSome:
            let pattern = re(dyn.pattern.get())
            var m: RegexMatch
            if nregex.find(path, pattern, m):
              result.add(path)
          else:
            result.add(path)
    except:
      discard

proc scanProject*(config: ProjectConfig): seq[tuple[dir: string, size: int64]] =
  result = @[]
  debug "scanProject called", name = config.name

  if config.search.isNone:
    debug "No search config", name = config.name
    return

  let searchConfig = config.search.get()
  debug "Search config", name = config.name, searchType = searchConfig.searchType, base = searchConfig.base
  var dirsToScan: seq[string] = @[]

  case searchConfig.searchType
  of stStatic:
    debug "Using static search", name = config.name
    dirsToScan = getStaticDirs(searchConfig)
  of stRecursive:
    debug "Using recursive search", name = config.name
    let base = expandPath(searchConfig.base)
    debug "Expanded base", base = base
    if dirExists(base):
      findRecursiveTargets(base, searchConfig, 0, dirsToScan)
    else:
      debug "Base dir does not exist", base = base
  of stVirtualenv:
    debug "Using virtualenv search", name = config.name
    let base = expandPath(searchConfig.base)
    if dirExists(base):
      findVirtualenvs(base, searchConfig, 0, dirsToScan)
    else:
      debug "Base dir does not exist", base = base
  of stRegex:
    debug "Using regex search", name = config.name
    let base = expandPath(searchConfig.base)
    if dirExists(base) and searchConfig.regexPattern.len > 0:
      try:
        let rePattern = re(searchConfig.regexPattern)
        findRegexMatches(base, searchConfig, 0, dirsToScan, rePattern)
      except:
        debug "Invalid regex pattern", pattern = searchConfig.regexPattern

  debug "Found dirs to scan", name = config.name, count = dirsToScan.len

  var skipExpanded: seq[string] = @[]
  for skip in searchConfig.skip:
    skipExpanded.add(expandPath(skip))

  for dir in dirsToScan:
    let expandedDir = expandPath(dir)
    if not dirExists(expandedDir):
      continue
    if expandedDir in skipExpanded:
      continue

    let size = directorySize(expandedDir)
    if size > 0:
      result.add((dir: expandedDir, size: size))

# Thread argument type for passing channel and config info
type
  ScanWorkerArg* = tuple[chan: ptr Channel[Message], configName: string, configType: ConfigType]

  ConfigTask* = ref object of Task
    projectConfig*: ProjectConfig
    configThread*: Thread[ScanWorkerArg]

proc newConfigTask*(config: ProjectConfig): ConfigTask =
  result = ConfigTask(
    app: config.name,
    projectConfig: config,
    cache: @[]
  )

proc scanWorker(arg: ScanWorkerArg) {.thread.} =
  ## Worker thread that receives config via argument tuple
  let resultChannel = arg.chan
  let configName = arg.configName
  let configType = arg.configType
  
  debug "Worker started", name = configName, configType = configType
  
  # Load config from file
  debug "Loading config from file", path = builtinConfigPath
  let configs = loadConfigFile(builtinConfigPath)
  
  # Find the config
  var config: ProjectConfig
  var found = false
  for c in configs:
    if c.name == configName and c.configType == configType:
      config = c
      found = true
      break
  
  if not found:
    error "Config not found", name = configName, configType = configType
    return
  
  debug "Config loaded", name = config.name, hasSearchConfig = config.search.isSome
  
  debug "Starting scan", name = config.name
  let results = scanProject(config)
  debug "Scan complete", name = config.name, resultCount = results.len
  var total: int64 = 0

  for item in results:
    total += item.size
    debug "Sending scan result", dir = item.dir, size = item.size
    resultChannel[].send(Message(
      kind: mkScanResult,
      app: config.name,
      dir: item.dir,
      size: item.size,
    ))

  debug "Sending scan done", total = total
  resultChannel[].send(Message(
    kind: mkScanDone,
    app: config.name,
    total: total
  ))
  
  # Small delay to ensure message is sent before thread exits
  sleep(100)
  
  debug "Worker finished", name = config.name, total = total

method scan*(task: ConfigTask) =
  let configName = task.projectConfig.name
  let configType = task.projectConfig.configType
  debug "ConfigTask.scan called", app = task.app, configName = configName, configType = configType
  
  # Create result channel for this task
  initChannel(task)
  task.isScanning = true
  task.cache.setLen(0)

  debug "Creating thread"
  
  # Create thread with all arguments in the tuple
  let arg: ScanWorkerArg = (chan: task.channel, configName: configName, configType: configType)
  createThread(task.configThread, scanWorker, arg)
  
  debug "Thread created with config"
