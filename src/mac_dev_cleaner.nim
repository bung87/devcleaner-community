import std/[os, strutils]
import chronicles
import mac_dev_cleaner/[constants, ui, macos_utils]

proc setupPath() =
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

proc main() =

  let logDir = getHomeDir() / "Library" / "Logs" / AppName
  createDir(logDir)
  let logFile = logDir / "mac_dev_cleaner.log"
  assert defaultChroniclesStream.output.open(logFile, fmAppend)

  # Setup PATH before anything else
  setupPath()

  # Check for Full Disk Access on macOS
  when defined(macosx) and defined(release):
    if not hasFullDiskAccess():
      showFullDiskAccessDialog()
      # Continue anyway - user might grant access later

  # Create UI with GLFW window
  let ui = newUI(800, 600)

  # Set up callbacks
  ui.onScan = proc() =
    ui.scanAll()

  ui.onClean = proc() =
    ui.cleanAll()

  # Run main event loop
  ui.run()
  
  # Clean up
  ui.destroyUI()

when isMainModule:
  main()
