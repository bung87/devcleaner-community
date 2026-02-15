import std/os
import src/ui

proc main() =
  let ui = newUI()
  ui.initTasks()
  ui.setupCallbacks()

  # Set up callbacks
  ui.onScan = proc() =
    ui.scanAll()

  ui.onClean = proc() =
    ui.cleanAll()

  # Main loop - VSync is enabled by default in windy, so swapBuffers blocks until next frame
  while not ui.shouldClose():
    pollEvents()
    ui.draw()

when isMainModule:
  main()
