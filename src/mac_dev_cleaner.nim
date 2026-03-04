import std/[os, strutils]
import chronicles
import mac_dev_cleaner/[constants, ui, macos_utils, utils]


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
