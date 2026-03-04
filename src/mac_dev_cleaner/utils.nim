import std/[os, strutils]
import options
import chronicles
import ./types
import ./getattrlistbulk

proc shouldShowDirective*(config: TaskConfig): bool =
  case config.configType
  of ctSystem:
    # System directives always show
    return true
  of ctProject:
    # Project directives: show if any bin exists (when specified)
    if config.bin.len > 0:
      let exePath = findExe(config.bin)
      if exePath.len == 0:
        debug "Binary not found", bin = config.bin
      return exePath.len > 0

    # Check multiple bins - show if any exists
    if config.bins.len > 0:
      for bin in config.bins:
        if findExe(bin).len > 0:
          return true
      debug "No binaries found", bins = config.bins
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
        result = getEnv("APPDIR") / "/usr/share/mac_dev_cleaner/assets/"
      else:
        result = "/usr/share/mac_dev_cleaner/assets/"
    elif defined(macosx):
      result = getAppDir() / ".." / "Resources" / "assets"
    else:
      result = getCurrentDir() / "assets"
  else:
    result = getCurrentDir() / "assets"

proc setupPath*() =
  ## Ensure PATH is set correctly when running from .app bundle
  ## macOS .apps don't inherit the user's shell PATH
  when defined(macosx):
    let currentPath = getEnv("PATH")
    if currentPath.len == 0 or not currentPath.contains("/usr/local/bin"):
      # Set a reasonable default PATH that includes common locations
      let defaultPath = "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/opt/local/bin"
      if currentPath.len > 0:
        putEnv("PATH", currentPath & ":" & defaultPath)
      else:
        putEnv("PATH", defaultPath)
      info "PATH was empty or incomplete, set to", path = getEnv("PATH")
