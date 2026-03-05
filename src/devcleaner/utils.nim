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
      for b in config.bin:
        if findExe(b).len > 0:
          return true
      debug "No binaries found", bin = config.bin
      return false

    # No bin specified - check search configuration
    if config.search.isSome:
      let searchConfig = config.search.get()

      # For static searches, check if any static directory exists
      if searchConfig.searchType == stStatic:
        for dir in searchConfig.staticDirs:
          let expanded = expandTilde(dir)
          if dirExists(expanded):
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
        result = getEnv("APPDIR") / "/usr/share/devcleaner/assets/"
      else:
        result = "/usr/share/devcleaner/assets/"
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
    let home = getHomeDir()
    # Check if PATH needs updating (missing common bin directories)
    let needsUpdate = currentPath.len == 0 or 
                      (not currentPath.contains("/usr/local/bin") and 
                       not currentPath.contains("/opt/homebrew/bin"))
    if needsUpdate:
      # Extended PATH including common development tool installation locations
      let defaultPath = "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:/opt/local/bin:" & 
                        home & "/.local/bin:" &                    # pip user install
                        home & "/.volta/bin:" &                     # Volta (Node.js version manager)
                        home & "/.nimble/bin:" &                    # Nimble
                        home & "/.cargo/bin:" &                     # Cargo (Rust)
                        home & "/.rbenv/shims:" &                   # rbenv (Ruby)
                        home & "/.rvm/bin:" &                       # RVM (Ruby)
                        home & "/.pyenv/shims:" &                   # pyenv (Python)
                        home & "/.nvm/versions/node/current/bin:" & # NVM default
                        home & "/.yarn/bin:" &                      # Yarn
                        home & "/.pnpm:" &                          # pnpm
                        "/opt/local/bin:" &                         # MacPorts
                        "/usr/local/opt/node@18/bin:" &             # Homebrew Node
                        "/usr/local/opt/node@16/bin:" &             # Homebrew Node LTS
                        "/usr/local/opt/python@3.11/bin:" &         # Homebrew Python
                        "/usr/local/opt/ruby/bin"                   # Homebrew Ruby
      if currentPath.len > 0:
        putEnv("PATH", currentPath & ":" & defaultPath)
      else:
        putEnv("PATH", defaultPath)
      info "PATH was empty or incomplete, set to", path = getEnv("PATH")
