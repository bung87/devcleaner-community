import std/os
import src/ui

when defined(macosx):
  proc setupMacOSMenu*(appName: string, version: string, aboutCb: proc()) {.importc: "setupMacOSMenu", header: "ui.nim".}

proc main() =
  let ui = newUI()
  ui.initTasks()
  ui.setupCallbacks()

  # Set up macOS menu bar (About and Quit)
  when defined(macosx):
    setupMacOSMenu("MacDevCleaner", "1.0.0", proc() =
      ui.showAboutDialog()
    )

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
