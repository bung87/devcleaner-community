import src/ui
import std/[times, os]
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
  const frameTime = 1.0 / targetFPS
  const activeFrameTime = 1.0 / activeFPS

  var lastFrameTime = epochTime()

  while not ui.window.closeRequested():
    let frameStart = epochTime()
    
    windy.pollEvents()
    ui.draw()

    # Frame rate limiting to prevent high CPU usage
    let currentTime = epochTime()
    let elapsed = currentTime - frameStart
    
    # Use shorter frame time if about dialog is animating or scanning
    let isActive = ui.isAboutDialogAnimating() or ui.isScanning()
    let targetFrameTime = if isActive: activeFrameTime else: frameTime
    
    if elapsed < targetFrameTime:
      let sleepMs = int((targetFrameTime - elapsed) * 1000)
      if sleepMs > 1:
        sleep(sleepMs)
    
    lastFrameTime = epochTime()

when isMainModule:
  main()
