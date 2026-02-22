import  std/[strutils, times, os, options, tables]
import task, disk_info, filesize, scanner, config_loader, types, utils, theme
import chronicles
import nregex
import pixie
import nanovg
import ./glfw_nanovg

# Re-export types for backward compatibility
type
  Window* = glfw_nanovg.GNVGWindow

# Base icon size - will be scaled by content scale
const BaseIconSize = 20

# JetBrains IDE names - checked dynamically to only show installed IDEs
# These must match the project names in builtin.scfg
const JetBrainsIDENames = [
  "intellij", "pycharm", "webstorm", "goland",
  "phpstorm", "rider", "clion", "rubymine"
]

proc checkJetBrainsCacheExists(name, pattern: string): bool =
  ## Check if any directory matching the regex pattern exists in JetBrains cache
  ## Uses same regex matching as scanner.nim for consistency
  let baseDir = expandTilde("~/Library/Caches/JetBrains")
  if not dirExists(baseDir):
    return false
  
  # Compile regex pattern (same as scanner.nim)
  var re: Regex
  try:
    re = nregex.re(pattern)
  except CatchableError:
    return false
  
  # Check each directory against the regex
  for kind, path in walkDir(baseDir):
    if kind == pcDir:
      let dirName = lastPathPart(path)
      var m: RegexMatch
      if nregex.find(dirName, re, m):
        return true
  return false

type
  AppState = enum
    asScan
    asScanning
    asClean

  AppEntry = object
    name: string
    icon: string
    status: string
    detected: bool
    task: Task
    expanded: bool
    fadeOutAnim: float32  # -999.0 = inactive, -N = delay N seconds, 0.0-1.0 = fading, > 1.0 = done

  ButtonState = enum
    bsNormal
    bsHover
    bsPressed

  UI* = ref object
    window*: Window
    appState: AppState
    apps: seq[AppEntry]
    diskInfo: DiskInfo
    scrollOffset: float32
    onScan*, onClean*: proc()
    buttonState: ButtonState
    mouseX, mouseY: float32
    hoverTrashIndex: int  # -1 means no hover, otherwise index of app
    hoverArrowIndex: int  # -1 means no hover
    appVersion: string
    scanProgress: float32
    scanStartTime: float64
    theme: ThemeColors
    isDarkMode: bool
    lastThemeCheck: float64
    windowWidth: int32
    windowHeight: int32
    scale: float32
    iconSize: int32
    diskIcon: GNVGImage  # Disk icon image

# Forward declarations
proc draw*(ui: UI)
proc updateFadeOutAnimations(ui: UI)
proc initTasks(ui: UI)
proc scanAll*(ui: UI)
proc cleanAll*(ui: UI)

proc initTasks(ui: UI) =
  ## Initialize tasks from config file
  let configs = loadConfigFile(ConfigPath)

  for config in configs:
    if not shouldShowDirective(config):
      continue

    # For JetBrains IDEs, check if cache exists before adding to list
    if config.name in JetBrainsIDENames:
      if config.search.isNone:
        continue
      let pattern = config.search.get.regexPattern
      if not checkJetBrainsCacheExists(config.name, pattern):
        continue  # Skip this IDE if no cache found

    let task = newTask(config)
    task.scanProc = scanWithConfig

    task.onTaskData = proc(data: TaskData) =
      for i, app in ui.apps:
        if app.name == data.app:
          ui.apps[i].status = data.info
          break

    task.onTaskState = proc(state: TaskState) =
      if state.status == tsDone:
        case state.taskType
        of ttScan:
          var needFadeOut: seq[int] = @[]  # Collect indices of apps to fade out
          for i, app in ui.apps:
            if app.name == state.app:
              if state.total == 0:
                ui.apps[i].status = "Nothing found"
                needFadeOut.add(i)
              else:
                ui.apps[i].status = fileSizeHumanReadable(state.total)
              break
          
          # Assign sequential delays: each item starts after previous one finishes
          # Animation duration: 400ms, so delay = 0.4s * index
          for j, idx in needFadeOut:
            ui.apps[idx].fadeOutAnim = -0.4 * j.float32  # 400ms apart for sequential effect
          
          ui.diskInfo = getDiskSpaceInfo()
        of ttClean:
          for i, app in ui.apps:
            if app.name == state.app:
              ui.apps[i].status = "cleaned"
              break
          ui.diskInfo = getDiskSpaceInfo()

    ui.apps.add(AppEntry(name: config.name, icon: config.icon, status: "", detected: true, task: task, fadeOutAnim: -999.0))

proc newUI*(width, height: int32): UI =
  ## Create a new UI instance with GLFW window and NanoVG context
  result = UI(
    windowWidth: width,
    windowHeight: height,
    scale: 1.0,
    iconSize: BaseIconSize,
    hoverTrashIndex: -1,
    hoverArrowIndex: -1,
    appVersion: "1.0.0",
    scanProgress: 0.0,
    scanStartTime: 0.0,
    isDarkMode: true,  # Default to dark mode
    lastThemeCheck: epochTime(),
    appState: asScan
  )
  
  # Initialize theme (force dark theme for testing)
  result.theme = getCurrentTheme()

  # Create window using glfw_nanovg wrapper
  result.window = glfw_nanovg.createWindow(width, height, "MacDevCleaner", resizable = true)
  result.window.setupCallbacks()

  # Initialize tasks
  result.initTasks()

  # Load disk icon
  let iconPath = "assets/icons/Disk-HD-Apple-icon.png"
  result.diskIcon = result.window.loadImage(iconPath)
  if result.diskIcon.isNil:
    warn "Failed to load disk icon", path = iconPath
  else:
    info "Disk icon loaded", path = iconPath, width = result.diskIcon.width, height = result.diskIcon.height

  info "UI initialized", width = width, height = height

proc destroyUI*(ui: UI) =
  ## Clean up UI resources
  if not ui.diskIcon.isNil:
    ui.window.deleteImage(ui.diskIcon)
    ui.diskIcon = nil
  if ui.window != nil:
    ui.window.destroy()

proc updateTheme(ui: UI) =
  ## Update theme based on system dark mode
  let newDarkMode = isDarkMode()
  if newDarkMode != ui.isDarkMode:
    ui.isDarkMode = newDarkMode
    ui.theme = getCurrentTheme()
    info "Theme updated", isDarkMode = ui.isDarkMode

proc updateFadeOutAnimations(ui: UI) =
  ## Update fade-out animations and remove completed ones
  ## Supports staggered delays: negative values = delay in seconds
  ## -999.0 = inactive (never fade)
  const frameTime = 1.0 / 60.0  # Assume 60 FPS
  const inactiveThreshold = -900.0  # Values below this are considered inactive
  var i = 0
  while i < ui.apps.len:
    let anim = ui.apps[i].fadeOutAnim
    if anim < inactiveThreshold:
      # Inactive, do nothing
      discard
    elif anim < 0.0:
      # Count down delay (between -900.0 and 0.0)
      ui.apps[i].fadeOutAnim += frameTime
      if ui.apps[i].fadeOutAnim >= 0.0:
        ui.apps[i].fadeOutAnim = 0.0  # Start fade
    elif anim >= 0.0 and anim < 1.0:
      # Active fading - 400ms duration at 60fps = ~24 frames
      # 1.0 / 24 = 0.042, using 0.04 for smooth 400ms fade
      ui.apps[i].fadeOutAnim += 0.04
      if ui.apps[i].fadeOutAnim >= 1.0:
        # Remove from list when fully faded
        ui.apps.delete(i)
        continue
    i += 1

proc drawAppList(ui: UI) =
  ## Draw the application list using NanoVG
  let win = ui.window
  let w = ui.windowWidth.float32
  let h = ui.windowHeight.float32
  let s = ui.scale
  let startY = 140.0 * s
  let itemHeight = 34.0 * s
  let margin = 20.0 * s
  let containerWidth = w - margin * 2
  let containerHeight = h - startY - margin

  # Draw list background
  win.drawRoundedRect(margin, startY, containerWidth, containerHeight, 10.0 * s, ui.theme.listBackground)

  # Draw list items
  var currentY = startY + 8.0 * s

  for i, app in ui.apps:
    # Skip rendering if fully faded out
    if app.fadeOutAnim >= 1.0:
      continue

    # Calculate fade-out scale (1.0 -> 0.0) with ease-out curve
    let fadeScale = if app.fadeOutAnim < -900.0 or app.fadeOutAnim < 0.0:
      1.0
    else:
      # Ease-out: fast start, slow end. Formula: (1 - t) * (1 - t)
      # When t=0, scale=1 (full height); when t=1, scale=0 (gone)
      let t = 1.0 - app.fadeOutAnim
      t * t

    let currentItemHeight = itemHeight * fadeScale
    if currentItemHeight < 1.0:
      continue

    # Draw alternating row background
    if i mod 2 == 0:
      win.fillColor(ui.theme.rowBackgroundAlt)
      win.beginPath()
      win.rect((margin + 2.0 * s).float32, currentY.float32, (containerWidth - 4.0 * s).float32, currentItemHeight.float32)
      win.fill()

    # Draw app name
    win.drawText(margin + 15.0 * s, currentY + currentItemHeight / 2 + 4.0 * s, app.name, 13.0 * s, "default", ui.theme.textPrimary)

    # Draw status
    if app.status.len > 0:
      win.drawText(margin + 150.0 * s, currentY + currentItemHeight / 2 + 3.0 * s, app.status, 12.0 * s, "default", ui.theme.textMuted)

    currentY += currentItemHeight

proc drawDiskInfo(ui: UI) =
  ## Draw disk space information with Storage header
  let win = ui.window
  let w = ui.windowWidth.float32
  let s = ui.scale
  let margin = 40.0 * s

  # Draw "Storage" header
  win.drawText(margin + 50.0 * s, 35.0 * s, "Storage", 18.0 * s, "default", ui.theme.textPrimary)

  # Draw disk icon if loaded
  if not ui.diskIcon.isNil:
    let iconSize = 48.0 * s
    let iconX = margin
    let iconY = 55.0 * s
    win.drawImage(ui.diskIcon, iconX, iconY, iconSize, iconSize)

  # Draw disk info text (to the right of icon)
  let textX = margin + 60.0 * s
  let totalText = "Total: " & fileSizeHumanReadable(ui.diskInfo.total)
  let freeText = "Free: " & fileSizeHumanReadable(ui.diskInfo.free)
  win.drawText(textX, 70.0 * s, totalText, 14.0 * s, "default", ui.theme.textSecondary)
  win.drawText(textX, 90.0 * s, freeText, 14.0 * s, "default", ui.theme.textSecondary)

proc drawMainButton(ui: UI) =
  ## Draw the main scan/clean button (centered horizontally)
  let win = ui.window
  let w = ui.windowWidth.float32
  let s = ui.scale

  let btnW = 120.0 * s
  let btnH = 36.0 * s
  let btnX = w / 2 - btnW / 2
  let btnY = 70.0 * s

  # Draw button background
  let btnColor = case ui.buttonState
    of bsNormal: ui.theme.buttonBackground
    of bsHover: ui.theme.buttonBackgroundHover
    of bsPressed: ui.theme.buttonBackgroundPressed

  win.drawRoundedRect(btnX, btnY, btnW, btnH, 6.0 * s, btnColor)

  # Draw button text
  let btnText = case ui.appState
    of asScan: "Scan"
    of asScanning: "Scanning..."
    of asClean: "Clean"

  win.drawText(btnX + btnW / 2, btnY + btnH / 2, btnText, 14.0 * s, "default", ui.theme.textInverse, alignCenter = true)

proc draw*(ui: UI) =
  ## Main draw function called every frame
  let win = ui.window
  let w = ui.windowWidth.float32
  let h = ui.windowHeight.float32

  # Check for theme changes
  let now = epochTime()
  if now - ui.lastThemeCheck > 1.0:
    ui.lastThemeCheck = now
    ui.updateTheme()

  # Update window size info
  win.updateSize()

  # Begin NanoVG frame
  win.beginFrame()

  # Clear background with theme color
  let bgColor = ui.theme.background
  win.fillColor(bgColor)
  win.beginPath()
  win.rect(0.0f, 0.0f, w, h)
  win.fill()

  # Draw UI components
  ui.drawDiskInfo()
  ui.drawAppList()
  ui.drawMainButton()

  # End NanoVG frame
  win.endFrame()

  # Swap buffers
  win.swapBuffers()

proc updateButtonState(ui: UI) =
  ## Update button hover/pressed state and handle clicks
  let s = ui.scale
  let w = ui.windowWidth.float32
  let btnW = 120.0 * s
  let btnH = 36.0 * s
  let btnX = w / 2 - btnW / 2
  let btnY = 70.0 * s

  let mx = ui.window.mouseX.float32
  let my = ui.window.mouseY.float32

  # Check if mouse is over button
  let overButton = mx >= btnX and mx <= btnX + btnW and my >= btnY and my <= btnY + btnH

  if overButton:
    # Set hand cursor on hover
    ui.window.setCursor(csHand)

    if ui.window.mouseDown:
      ui.buttonState = bsPressed
    else:
      ui.buttonState = bsHover

    # Handle click release (check if we were pressing before)
    if ui.window.mouseReleased:
      if ui.appState == asScan:
        ui.scanAll()
      elif ui.appState == asClean:
        ui.cleanAll()
  else:
    ui.buttonState = bsNormal
    # Reset cursor
    ui.window.setCursor(csArrow)

proc updateWindowSize(ui: UI) =
  ## Update window dimensions from framebuffer
  let (ww, wh) = ui.window.getSize()
  ui.windowWidth = ww.int32
  ui.windowHeight = wh.int32
  ui.scale = ui.window.pixelRatio

proc run*(ui: UI) =
  ## Main event loop
  while not ui.window.shouldClose:
    glfw_nanovg.glfwWrapper.pollEvents()

    # Update window size
    ui.updateWindowSize()

    # Update button state
    ui.updateButtonState()

    # Clear input state for next frame
    ui.window.clearInputState()

    # Update animations
    ui.updateFadeOutAnimations()

    # Draw frame
    ui.draw()

    # Poll for task progress
    for app in ui.apps.mitems:
      if app.detected and app.task != nil:
        if app.task.isScanning:
          discard app.task.pollMessages(ttScan)
        if app.task.isCleaning:
          discard app.task.pollMessages(ttClean)

proc scanAll*(ui: UI) =
  ## Start scanning all apps
  ui.appState = asScanning
  ui.scanStartTime = epochTime()
  ui.scanProgress = 0.0
  for app in ui.apps.mitems:
    if app.detected and app.task != nil:
      app.status = "scanning..."
      app.task.scan()

proc cleanAll*(ui: UI) =
  ## Start cleaning all apps
  for app in ui.apps.mitems:
    if app.detected and app.task != nil and app.task.cache.len > 0:
      app.task.startCleanAsync()
