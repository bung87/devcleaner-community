import std/[os]
import chronicles
import mac_dev_cleaner/[constants, ui]

proc main() =

  let logDir = getHomeDir() / "Library" / "Logs" / AppName
  createDir(logDir)
  let logFile = logDir / "mac_dev_cleaner.log"
  discard defaultChroniclesStream.output.open(logFile, fmAppend)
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
