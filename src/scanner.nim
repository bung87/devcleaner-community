import std/[os, strutils, options, times, pathnorm]
import nregex, chronicles
import types, config_loader, task, utils, constants

# Thread-local scan timing tracking
type
  ScanTiming = object
    startTime: Time
    endTime: Time
    durationMs: float

proc startTiming(): ScanTiming =
  result.startTime = getTime()

proc stopTiming(t: var ScanTiming) =
  t.endTime = getTime()
  t.durationMs = (t.endTime - t.startTime).inMilliseconds.float

proc hasMarkers*(dir: string, markers: seq[string]): bool =
  ## Check if directory contains any of the specified markers
  ## Supports glob patterns like *.nimble using walkPattern

  for marker in markers:
    # Check for glob pattern
    if "*" in marker or "?" in marker:
      # Use walkPattern to find matching files
      let pattern = dir / marker
      for path in walkPattern(pattern):
        if fileExists(path) or dirExists(path):
          return true
    else:
      # Exact match
      let fullMarker = dir / marker
      if fileExists(fullMarker) or dirExists(fullMarker):
        return true


proc findRecursiveTargets(
  dir: string,
  config: SearchConfig,
  onFound: proc(dir: string) {.gcsafe.}
) =
  ## Find recursive targets and call onFound for each match immediately
  ## Requires both markers and targets to be configured
  assert config.recursiveMarkers.len > 0, "recursive search requires markers to be configured"
  assert config.recursiveTargets.len > 0, "recursive search requires targets to be configured"

  var stack: seq[tuple[path: string, level: int]] = @[(dir, 0)]

  while stack.len > 0:
    let (currentPath, currentLevel) = stack.pop()
    let baseName = extractFilename(currentPath)

    if normalizePath(currentPath ) in config.skipDirs:
      continue

    # Check if we should skip hidden directories
    if config.recursiveSkipHidden and baseName.startswith("."):
      # Allow specific hidden directories if configured
      if baseName notin config.recursiveAllowHidden:
        continue

    # Check if this directory has markers (indicates a project)
    if hasMarkers(currentPath, config.recursiveMarkers):
      # This is a project directory, check for targets to clean
      for target in config.recursiveTargets:
        if baseName == target:
          onFound(currentPath)
          break
        else:
          let targetPath = currentPath / target
          if dirExists(targetPath):
            onFound(targetPath)
      # Don't traverse into project directories to find nested projects
      continue


    for kind, path in walkDir(currentPath):
      if kind == pcDir:
        let name = extractFilename(path)
        if name.startswith(".") and config.recursiveSkipHidden:
          if name notin config.recursiveAllowHidden:
            debug "Skipping hidden dir", path = path
            continue
        if normalizePath(path) in config.skipDirs:
          debug "Skipping dir in skipDirs", path = path, skipDirs = config.skipDirs
          continue
        debug "Adding to stack", path = path
        stack.add((path, currentLevel + 1))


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

    if normalizePath(currentPath) in config.skipDirs:
      continue

    var m: RegexMatch
    if nregex.find(currentPath, pattern, m):
      onFound(currentPath)
      continue

    try:
      for kind, path in walkDir(currentPath):
        if kind == pcDir:
          stack.add((path, currentLevel + 1))
    except CatchableError as e:
      debug "Failed to walk directory", path = currentPath, error = e.msg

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
    except CatchableError as e:
      debug "Failed to walk dynamic directory", base = base, error = e.msg

type
  ScanContext = object
    total: int64
    config: TaskConfig
    searchConfig: SearchConfig
    channel: ptr Channel[Message]

proc processDir(ctx: var ScanContext, dir: string) {.gcsafe.} =
  ## Process a found directory - check skip list, calculate size, and send result
  let expandedDir = expandTilde(dir)
  if not dirExists(expandedDir):
    return
  if expandedDir in ctx.searchConfig.skipDirs:
    return

  # Start timing the directory processing
  var timing = startTiming()
  let size = directorySize(expandedDir)
  stopTiming(timing)

  if size > 0:
    ctx.total += size
    # Log scan result with timing information using chronicles
    # The log output can be redirected to file using chronicles configuration
    info "Scan result", app = ctx.config.name, dir = expandedDir, size = size, durationMs = timing.durationMs
    ctx.channel[].send(Message(
      kind: mkScanResult,
      app: ctx.config.name,
      dir: expandedDir,
      size: size,
    ))

proc scanProject*(config: TaskConfig, channel: ptr Channel[Message]): int64 =
  ## Scan project and send results through channel during scanning
  ## Returns the total size of all found cache directories
  result = 0
  debug "scanProject called", name = config.name

  if config.search.isNone:
    debug "No search config", name = config.name
    return

  let searchConfig = config.search.get()
  debug "Search config", name = config.name, searchType = searchConfig.searchType, base = searchConfig.base

  var ctx = ScanContext(
    total: 0,
    config: config,
    searchConfig: searchConfig,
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
      except CatchableError as e:
        debug "Invalid regex pattern", pattern = searchConfig.regexPattern, error = e.msg

  result = ctx.total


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
    if config.search.isSome:
      var searchConfig = config.search.get()
      for d in SkipDirs:
        searchConfig.skipDirs.add(normalizePath expandTilde(d))
      config.search = some(searchConfig)

    debug "Starting scan", name = config.name
    total = scanProject(config, resultChannel)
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
