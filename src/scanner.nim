import std/[os, strutils, times, options]
import nregex, chronicles
import types, config_loader, task, utils

logScope:
  topics = "scan_strategy"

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
  config: SearchConfig
): seq[string] =
  result = @[]
  var stack: seq[tuple[path: string, level: int]] = @[(dir, 0)]
  
  while stack.len > 0:
    let (currentPath, currentLevel) = stack.pop()
    let baseName = extractFilename(currentPath)

    if currentLevel == 0:
      var shouldSkip = false
      for skip in config.venvSkipAtRoot:
        if baseName == skip:
          shouldSkip = true
          break
      if shouldSkip:
        continue

    if isVirtualenv(currentPath, config.venvMarkers):
      result.add(currentPath)
      continue

    if currentLevel > config.maxDepth:
      continue

    try:
      for kind, path in walkDir(currentPath):
        if kind == pcDir:
          let name = extractFilename(path)
          if name.startswith("."):
            if name notin config.venvAllowHidden:
              continue
          stack.add((path, currentLevel + 1))
    except:
      discard

proc findRecursiveTargets(
  dir: string,
  config: SearchConfig
): seq[string] =
  result = @[]
  var stack: seq[tuple[path: string, level: int]] = @[(dir, 0)]
  
  while stack.len > 0:
    let (currentPath, currentLevel) = stack.pop()
    let baseName = extractFilename(currentPath)

    if baseName in config.skip:
      continue

    if config.recursiveSkipHidden and baseName.startswith("."):
      continue

    if baseName == config.recursiveTarget:
      var shouldAdd = true

      if config.recursiveMinAge.isSome:
        try:
          let modTime = getFileInfo(currentPath).lastWriteTime
          let cutoffTime = getTime() - config.recursiveMinAge.get()
          if modTime >= cutoffTime:
            shouldAdd = false
        except:
          discard

      if shouldAdd:
        result.add(currentPath)
        continue

    if currentLevel > config.maxDepth:
      continue

    try:
      for kind, path in walkDir(currentPath):
        if kind == pcDir:
          let name = extractFilename(path)
          if name.startswith(".") and config.recursiveSkipHidden:
            continue
          if name in config.skip:
            continue
          stack.add((path, currentLevel + 1))
    except:
      discard

proc findRegexMatches(
  dir: string,
  config: SearchConfig,
  pattern: Regex
): seq[string] =
  result = @[]
  var stack: seq[tuple[path: string, level: int]] = @[(dir, 0)]
  
  while stack.len > 0:
    let (currentPath, currentLevel) = stack.pop()

    if currentLevel > config.maxDepth:
      continue

    let baseName = extractFilename(currentPath)

    if baseName.startswith("."):
      if baseName notin config.regexSkipHiddenExcept:
        continue

    if baseName in config.skip:
      continue

    var m: RegexMatch
    if nregex.find(currentPath, pattern, m):
      result.add(currentPath)
      continue

    try:
      for kind, path in walkDir(currentPath):
        if kind == pcDir:
          stack.add((path, currentLevel + 1))
    except:
      discard

proc getStaticDirs(config: SearchConfig): seq[string] =
  result = @[]

  for dir in config.staticDirs:
    let expanded = expandTilde(dir)
    if dirExists(expanded):
      result.add(expanded)

  for dyn in config.dynamicDirs:
    let base = expandTilde(dyn.base)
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

proc scanProject*(config: TaskConfig): seq[tuple[dir: string, size: int64]] =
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
    let base = expandTilde(searchConfig.base)
    debug "Expanded base", base = base
    if dirExists(base):
      dirsToScan = findRecursiveTargets(base, searchConfig)
    else:
      debug "Base dir does not exist", base = base
  of stVirtualenv:
    debug "Using virtualenv search", name = config.name
    let base = expandTilde(searchConfig.base)
    if dirExists(base):
      dirsToScan = findVirtualenvs(base, searchConfig)
    else:
      debug "Base dir does not exist", base = base
  of stRegex:
    debug "Using regex search", name = config.name
    let base = expandTilde(searchConfig.base)
    if dirExists(base) and searchConfig.regexPattern.len > 0:
      try:
        let rePattern = re(searchConfig.regexPattern)
        dirsToScan = findRegexMatches(base, searchConfig, rePattern)
      except:
        debug "Invalid regex pattern", pattern = searchConfig.regexPattern

  debug "Found dirs to scan", name = config.name, count = dirsToScan.len

  var skipExpanded: seq[string] = @[]
  for skip in searchConfig.skip:
    skipExpanded.add(expandTilde(skip))

  for dir in dirsToScan:
    let expandedDir = expandTilde(dir)
    if not dirExists(expandedDir):
      continue
    if expandedDir in skipExpanded:
      continue

    let size = directorySize(expandedDir)
    if size > 0:
      result.add((dir: expandedDir, size: size))




proc scanWorker(arg: ScanWorkerArg) {.thread.} =
  ## Worker thread that receives config via argument tuple
  let resultChannel = arg.chan
  let configName = arg.configName
  let configType = arg.configType
  var total: int64 = 0
  var appName = configName
  
  debug "Worker started", name = configName, configType = configType
  
  try:
    # Load config from file
    debug "Loading config from file", path = ConfigPath
    let configs = loadConfigFile(ConfigPath)
    
    # Find the config
    var config: TaskConfig
    var found = false
    for c in configs:
      if c.name == configName and c.configType == configType:
        config = c
        found = true
        break
    
    if not found:
      error "Config not found", name = configName, configType = configType
      return
    
    appName = config.name
    debug "Config loaded", name = config.name, hasSearchConfig = config.search.isSome
    
    debug "Starting scan", name = config.name
    let results = scanProject(config)
    debug "Scan complete", name = config.name, resultCount = results.len

    for item in results:
      total += item.size
      debug "Sending scan result", dir = item.dir, size = item.size
      resultChannel[].send(Message(
        kind: mkScanResult,
        app: config.name,
        dir: item.dir,
        size: item.size,
      ))
  finally:
    # Always send mkScanDone, even if an error occurred
    debug "Sending scan done", total = total
    resultChannel[].send(Message(
      kind: mkScanDone,
      app: appName,
      total: total
    ))
    
    # Small delay to ensure message is sent before thread exits
    sleep(100)
    
    debug "Worker finished", name = appName, total = total

proc scanWithConfig*(task: Task) =
  ## Scan procedure that uses the task's config
  let configName = task.taskConfig.name
  let configType = task.taskConfig.configType
  debug "scanWithConfig called", app = task.app, configName = configName, configType = configType
  
  # Create result channel for this task
  initChannel(task)
  task.isScanning = true
  task.cache.setLen(0)

  debug "Creating thread"
  
  # Create thread with all arguments in the tuple
  let arg: ScanWorkerArg = (chan: task.channel, configName: configName, configType: configType)
  createThread(task.configThread, scanWorker, arg)
  
  debug "Thread created with config"
