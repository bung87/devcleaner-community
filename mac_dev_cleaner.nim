import src/ui
import std/[times, os, monotimes]
import windy

proc main() =
  let ui = newUI()
  
  # Set up macOS menu
  setupMacOSMenu("MacDevCleaner", "1.0.0")
  ui.initTasks()
  ui.setupCallbacks()

  # Set up callbacks
  ui.onScan = proc() =
    ui.scanAll()

  ui.onClean = proc() =
    ui.cleanAll()

  # Main loop with frame rate limiting to reduce CPU usage
  const targetFPS = 30  # Lower FPS when idle to save CPU
  const activeFPS = 60  # Higher FPS during animations
  const frameTimeMs = 1000 / targetFPS  # 33.33ms for 30 FPS
  const activeFrameTimeMs = 1000 / activeFPS  # 16.67ms for 60 FPS

  while not ui.window.closeRequested():
    let frameStart = getMonoTime()

    windy.pollEvents()
    ui.draw()

    # Frame rate limiting to prevent high CPU usage
    let elapsedMs = (getMonoTime() - frameStart).inMilliseconds.float

    # Use shorter frame time if about dialog is animating or scanning
    let isActive = ui.isAboutDialogAnimating() or ui.isScanning()
    let targetMs = if isActive: activeFrameTimeMs else: frameTimeMs

    if elapsedMs < targetMs:
      let sleepMs = int(targetMs - elapsedMs)
      if sleepMs > 1:
        sleep(sleepMs)

when isMainModule:
  main()
