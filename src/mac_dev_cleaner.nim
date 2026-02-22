import mac_dev_cleaner/ui
import std/[times, os, monotimes]

proc main() =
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
