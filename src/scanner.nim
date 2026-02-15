import std/[os, strutils, options]
import nregex, chronicles
import types, config_loader, task, utils

logScope:
  topics = "scan_strategy"

# Platform-specific default skip directories
# These are merged with config file skip_dirs
const DefaultSkipDirs* =
  when defined(macosx):
    ["/Library/Caches/", "/Library/logs/DiagnosticReports", 
     "~/Library/Mobile Documents", "~/Library/Preferences"]
  elif defined(linux):
    ["/proc", "/sys", "/dev", "/run", "/boot", "/snap"]
  elif defined(windows):
    ["C:\\Windows\\System32", "C:\\Program Files", "C:\\Program Files (x86)"]
  else:
    []

proc hasMarkers(dir: string, markers: seq[string]): bool =
  ## Check if directory contains any of the specified markers
  if markers.len == 0:
    return true
  for marker in markers:
    let fullMarker = dir / marker
    if fileExists(fullMarker) or dirExists(fullMarker):
      return true
  return false

proc findRecursiveTargets(
  dir: string,
  config: SearchConfig,
  onFound: proc(dir: string) {.gcsafe.}
) =
  ## Find recursive targets and call onFound for each match immediately
  var stack: seq[tuple[path: string, level: int]] = @[(dir, 0)]
  let useMarkers = config.recursiveMarkers.len > 0
  let useTargets = config.recursiveTargets.len > 0

  while stack.len > 0:
    let (currentPath, currentLevel) = stack.pop()
    let baseName = extractFilename(currentPath)

    if baseName in config.skipDirs:
      continue

    # Check if we should skip hidden directories
    if config.recursiveSkipHidden and baseName.startswith("."):
      # Allow specific hidden directories if configured
      if baseName notin config.recursiveAllowHidden:
        continue

    # Check if this directory matches our criteria
    var isMatch = false
    if useMarkers:
      # Using markers mode (like virtualenv)
      if hasMarkers(currentPath, config.recursiveMarkers):
        isMatch = true
    elif useTargets:
      # Using target name mode
      if baseName in config.recursiveTargets:
        isMatch = true

    if isMatch:
      onFound(currentPath)
      continue

    try:
      for kind, path in walkDir(currentPath):
        if kind == pcDir:
          let name = extractFilename(path)
          if name.startswith(".") and config.recursiveSkipHidden:
            if name notin config.recursiveAllowHidden:
              continue
          if name in config.skipDirs:
            continue
          stack.add((path, currentLevel + 1))
    except:
      discard

proc findRegexMatches(
  dir: string,
  config: SearchConfig,
  pattern: Regex,
  onFound: proc(dir: string) {.gcsafe.}
) =
  ## Find regex matches and call onFound for each match immediately
  var stack: seq[tuple[path: string, level: int]] = @[(dir, 0)]

  while stack.len > 0:
    let (currentPath, currentLevel) = stack.pop()

    let baseName = extractFilename(currentPath)

    if baseName.startswith("."):
      if baseName notin config.regexSkipHiddenExcept:
        continue

    if baseName in config.skipDirs:
      continue

    var m: RegexMatch
    if nregex.find(currentPath, pattern, m):
      onFound(currentPath)
      continue

    try:
      for kind, path in walkDir(currentPath):
        if kind == pcDir:
          stack.add((path, currentLevel + 1))
    except:
      discard

proc getStaticDirs(config: SearchConfig, onFound: proc(dir: string) {.gcsafe.}) =
  ## Get static directories and call onFound for each match immediately
  for dir in config.staticDirs:
    let expanded = expandTilde(dir)
    if dirExists(expanded):
      onFound(expanded)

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
              onFound(subdirPath)
          elif dyn.pattern.isSome:
            let pattern = re(dyn.pattern.get())
            var m: RegexMatch
            if nregex.find(path, pattern, m):
              onFound(path)
          else:
            onFound(path)
    except:
      discard

type
  ScanContext = object
    total: int64
    config: TaskConfig
    searchConfig: SearchConfig
    skipExpanded: seq[string]
    channel: ptr Channel[Message]

proc processDir(ctx: var ScanContext, dir: string) {.gcsafe.} =
  ## Process a found directory - check skip list, calculate size, and send result
  let expandedDir = expandTilde(dir)
  if not dirExists(expandedDir):
    return
  if expandedDir in ctx.skipExpanded:
    return

  let size = directorySize(expandedDir)
  if size > 0:
    ctx.total += size
    debug "Sending scan result", dir = expandedDir, size = size
    ctx.channel[].send(Message(
      kind: mkScanResult,
      app: ctx.config.name,
      dir: expandedDir,
      size: size,
    ))

proc scanProject*(config: TaskConfig, channel: ptr Channel[Message], systemSkipDirs: seq[string] = @[]): int64 =
  ## Scan project and send results through channel during scanning
  ## Returns the total size of all found cache directories
  ## systemSkipDirs: additional skip directories from system config (e.g., system macos)
  result = 0
  debug "scanProject called", name = config.name

  if config.search.isNone:
    debug "No search config", name = config.name
    return

  let searchConfig = config.search.get()
  debug "Search config", name = config.name, searchType = searchConfig.searchType, base = searchConfig.base

  var skipExpanded: seq[string] = @[]
  # Add platform-specific default skip directories
  for skip in DefaultSkipDirs:
    skipExpanded.add(expandTilde(skip))
  # Add system config skip directories (e.g., from system macos)
  for skip in systemSkipDirs:
    skipExpanded.add(expandTilde(skip))
  # Add config-specific skip directories
  for skip in searchConfig.skipDirs:
    skipExpanded.add(expandTilde(skip))

  var ctx = ScanContext(
    total: 0,
    config: config,
    searchConfig: searchConfig,
    skipExpanded: skipExpanded,
    channel: channel
  )

  proc onFound(dir: string) {.gcsafe.} =
    processDir(ctx, dir)

  case searchConfig.searchType
  of stStatic:
    debug "Using static search", name = config.name
    getStaticDirs(searchConfig, onFound)
  of stRecursive:
    debug "Using recursive search", name = config.name
    let base = expandTilde(searchConfig.base)
    debug "Expanded base", base = base
    if dirExists(base):
      findRecursiveTargets(base, searchConfig, onFound)
    else:
      debug "Base dir does not exist", base = base
  of stRegex:
    debug "Using regex search", name = config.name
    let base = expandTilde(searchConfig.base)
    if dirExists(base) and searchConfig.regexPattern.len > 0:
      try:
        let rePattern = re(searchConfig.regexPattern)
        findRegexMatches(base, searchConfig, rePattern, onFound)
      except:
        debug "Invalid regex pattern", pattern = searchConfig.regexPattern

  result = ctx.total




proc getSystemConfig(configs: seq[TaskConfig]): Option[TaskConfig] =
  ## Get system config for current platform (e.g., system macos)
  when defined(macosx):
    let systemName = "macos"
  elif defined(linux):
    let systemName = "linux"
  elif defined(windows):
    let systemName = "windows"
  else:
    let systemName = ""
  
  for c in configs:
    if c.configType == ctSystem and c.name == systemName:
      return some(c)
  return none(TaskConfig)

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

    # Get system config skip directories
    var systemSkipDirs: seq[string] = @[]
    let systemConfigOpt = getSystemConfig(configs)
    if systemConfigOpt.isSome:
      let systemConfig = systemConfigOpt.get()
      if systemConfig.search.isSome:
        systemSkipDirs = systemConfig.search.get().skipDirs
        debug "Loaded system skip dirs", count = systemSkipDirs.len

    debug "Starting scan", name = config.name
    total = scanProject(config, resultChannel, systemSkipDirs)
    debug "Scan complete", name = config.name, total = total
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
