import os
import options
import ./types
import ./getattrlistbulk

let userHome* = getHomeDir()

proc shouldShowDirective*(config: TaskConfig): bool =
  case config.configType
  of ctSystem:
    # System directives always show
    return true
  of ctProject:
    # Project directives: show if any bin exists (when specified)
    if config.bin.len > 0:
      return findExe(config.bin).len > 0

    # Check multiple bins - show if any exists
    if config.bins.len > 0:
      for bin in config.bins:
        if findExe(bin).len > 0:
          return true
      return false

    # No bin specified - check search configuration
    if config.search.isSome:
      let searchConfig = config.search.get()

      # For static searches, check if any static directory exists
      if searchConfig.searchType == stStatic:
        # Check static dirs
        for dir in searchConfig.staticDirs:
          let expanded = expandTilde(dir)
          if dirExists(expanded):
            return true
        # Check dynamic dirs
        for dyn in searchConfig.dynamicDirs:
          let base = expandTilde(dyn.base)
          if dirExists(base):
            return true
        return false

      # For other search types, check if base directory exists
      let basePath = expandTilde(searchConfig.base)
      return dirExists(basePath)

    return false

proc filesInDirectory*(dir: string): seq[string] =
  result = @[]
  if dir.len == 0 or not dirExists(dir):
    return

  for kind, path in walkDir(dir):
    if kind == pcDir:
      result.add(path)

proc directorySize*(dir: string): int64 =
  result = 0
  if not dirExists(dir):
    return 0

  # Use getattrlistbulk for high-performance bulk metadata retrieval on macOS
  # This reduces syscalls from ~20,000 to ~12 for a directory with 10,000 files
  result = directorySizeBulk(dir)

proc getAppAssetsDir*():string =
  when defined(release):
    when defined(linux):
      if existsEnv("APPDIR"):
        result = getEnv("APPDIR") / "/usr/share/initium/assets/"
      else:
        result = "/usr/share/initium/assets/"
    elif defined(macosx):
      result = getAppDir() / ".." / "Resources" / "assets"
    else:
      result = getCurrentDir() / "assets"
  else:
    result = getCurrentDir() / "assets"