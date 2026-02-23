import std/[times, sets]
import ./[task, disk_info, constants, filesize, scanner, config_parser, types, utils, theme, native_toolbar]
import chronicles
import pixie except Color
import nanovg
import ./glfw_nanovg

# macOS menu support
# Note: About menu is handled via in-app dialog, not system menu
type
  AboutDialogState = enum
    adsHidden
    adsVisible
    adsClosing

# Re-export types for backward compatibility
type
  Window* = glfw_nanovg.GNVGWindow

# Base icon size - will be scaled by content scale
const BaseIconSize = 20

type
  AppState = enum
    asScan
    asScanning
    asClean

  AppEntry = object
    name: string
    status: string
    detected: bool
    task: Task
    expanded: bool
    fadeOutAnim: float32  # -999.0 = inactive, -N = delay N seconds, 0.0-1.0 = fading, > 1.0 = done
    # Cached display data for details (to avoid measuring text every frame)
    cachedDisplayPaths: seq[string]
    cachedSizeTexts: seq[string]
    cachedMaxPathWidth: float32
    cacheVersion: int  # Incremented when cache changes to trigger recalculation

  ButtonState = enum
    bsNormal
    bsHover
    bsPressed

  UI* = ref object
    window*: Window
    appState: AppState
    apps: seq[AppEntry]
    pendingScans: HashSet[string]  # Track apps currently being scanned
    diskInfo: DiskInfo
    scrollOffset: float32
    onScan*, onClean*: proc()
    buttonState: ButtonState
    mouseX, mouseY: float32
    hoverTrashIndex: int  # -1 means no hover, otherwise index of app
    hoverArrowIndex: int  # -1 means no hover
    aboutDialog: AboutDialogState
    aboutDialogAnim: float32  # Animation progress 0.0-1.0
    appVersion: string
    scanProgress: float32
    scanStartTime: float64
    theme: ThemeColors
    isDarkMode: bool
    lastThemeCheck: float64
    fbWidth: int32       # Framebuffer width (actual pixels for Retina)
    fbHeight: int32      # Framebuffer height (actual pixels for Retina)
    scale: float32
    iconSize: int32
    diskIcon: GNVGImage  # Disk icon image
    lastCursorWasHand: bool  # Track last cursor state to avoid redundant cursor calls

# Forward declarations
proc draw*(ui: UI)
proc updateFadeOutAnimations(ui: UI)
proc initTasks(ui: UI)
proc scanAll*(ui: UI)
proc cleanAll*(ui: UI)

proc drawSpinner*(win: Window, x, y, size: float32, progress: float32, col: glfw_nanovg.Color) =
  ## Draw a loading spinner at position (x, y)
  let numSegments = 8
  let angleStep = 2.0 * PI / numSegments.float32
  let radius = size / 2.0
  
  for i in 0..<numSegments:
    let angle = i.float32 * angleStep + progress * 2.0 * PI
    let alpha = (i.float32 / numSegments.float32) * col.a
    let segmentColor = glfw_nanovg.Color(r: col.r, g: col.g, b: col.b, a: alpha)
    
    let sx = x + radius + cos(angle) * radius * 0.7
    let sy = y + radius + sin(angle) * radius * 0.7
    
    win.fillColor(segmentColor)
    win.beginPath()
    win.circle(sx, sy, size * 0.08)
    win.fill()

proc drawTrashIcon*(win: Window, x, y, size: float32, col: glfw_nanovg.Color) =
  ## Draw a trash can icon at position (x, y)
  let s = size / 24.0  # Scale factor based on 24x24 viewBox
  
  win.strokeColor(col)
  win.strokeWidth(1.5 * s)
  win.lineCap(1)  # Round
  win.lineJoin(0)  # Round
  
  # Trash can body
  win.beginPath()
  win.moveTo(x + 6*s, y + 8*s)
  win.lineTo(x + 6*s, y + 20*s)
  win.lineTo(x + 18*s, y + 20*s)
  win.lineTo(x + 18*s, y + 8*s)
  win.stroke()
  
  # Trash can lid
  win.beginPath()
  win.moveTo(x + 4*s, y + 6*s)
  win.lineTo(x + 20*s, y + 6*s)
  win.stroke()
  
  # Lid handle
  win.beginPath()
  win.moveTo(x + 10*s, y + 6*s)
  win.lineTo(x + 10*s, y + 3*s)
  win.lineTo(x + 14*s, y + 3*s)
  win.lineTo(x + 14*s, y + 6*s)
  win.stroke()
  
  # Vertical lines inside
  win.beginPath()
  win.moveTo(x + 10*s, y + 10*s)
  win.lineTo(x + 10*s, y + 16*s)
  win.moveTo(x + 14*s, y + 10*s)
  win.lineTo(x + 14*s, y + 16*s)
  win.stroke()

proc drawChevronDown*(win: Window, x, y, size: float32, col: glfw_nanovg.Color) =
  ## Draw a chevron down icon at position (x, y)
  let s = size / 24.0
  
  win.strokeColor(col)
  win.strokeWidth(2.0 * s)
  win.lineCap(1)  # Round
  win.lineJoin(0)  # Round
  
  win.beginPath()
  win.moveTo(x + 6*s, y + 9*s)
  win.lineTo(x + 12*s, y + 15*s)
  win.lineTo(x + 18*s, y + 9*s)
  win.stroke()

proc drawChevronRight*(win: Window, x, y, size: float32, col: glfw_nanovg.Color) =
  ## Draw a chevron right icon at position (x, y)
  let s = size / 24.0
  
  win.strokeColor(col)
  win.strokeWidth(2.0 * s)
  win.lineCap(1)  # Round
  win.lineJoin(0)  # Round
  
  win.beginPath()
  win.moveTo(x + 9*s, y + 6*s)
  win.lineTo(x + 15*s, y + 12*s)
  win.lineTo(x + 9*s, y + 18*s)
  win.stroke()

proc initTasks(ui: UI) =
  ## Initialize tasks from pre-parsed builtin configs
  let builtinConfigs = parseConfig(BuiltinConfigContent)
  for config in builtinConfigs:
    if not shouldShowDirective(config):
      continue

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

          # Remove from pending scans and update button if all done
          ui.pendingScans.excl(state.app)
          if ui.pendingScans.len == 0 and ui.appState == asScanning:
            ui.appState = asClean
            when defined(macosx):
              updateToolbarButton(tbsClean)
        of ttClean:
          for i, app in ui.apps:
            if app.name == state.app:
              ui.apps[i].status = "cleaned"
              break
          ui.diskInfo = getDiskSpaceInfo()

    ui.apps.add(AppEntry(name: config.name, status: "", detected: true, task: task, fadeOutAnim: -999.0))

# Global UI reference for macOS native toolbar callbacks
when defined(macosx):
  var gUIInstance: UI = nil
  
  proc toolbarScanCallback() {.cdecl.} =
    if gUIInstance != nil and gUIInstance.appState == asScan:
      gUIInstance.scanAll()
  
  proc toolbarCleanCallback() {.cdecl.} =
    if gUIInstance != nil and gUIInstance.appState == asClean:
      gUIInstance.cleanAll()

proc newUI*(width, height: int32): UI =
  ## Create a new UI instance with GLFW window and NanoVG context
  result = UI(
    fbWidth: width,
    fbHeight: height,
    scale: 1.0,
    iconSize: BaseIconSize,
    hoverTrashIndex: -1,
    hoverArrowIndex: -1,
    aboutDialog: adsHidden,
    aboutDialogAnim: 0.0,
    appVersion: "1.0.0",
    scanProgress: 0.0,
    scanStartTime: 0.0,
    isDarkMode: true,  # Default to dark mode
    lastThemeCheck: epochTime(),
    appState: asScan,
    lastCursorWasHand: false
  )
  
  # Initialize theme (force dark theme for testing)
  result.theme = getCurrentTheme()

  # Create window using glfw_nanovg wrapper
  result.window = glfw_nanovg.createWindow(width, height, "MacDevCleaner", resizable = true)
  result.window.setupCallbacks()

  # Setup native macOS toolbar
  when defined(macosx):
    gUIInstance = result
    let nativeHandle = result.window.getNativeHandle()
    if nativeHandle != nil:
      setupNativeToolbar(nativeHandle, cast[pointer](toolbarScanCallback), cast[pointer](toolbarCleanCallback))
      info "Native toolbar setup complete"
    else:
      warn "Failed to get native window handle for toolbar"

  # Initialize tasks
  result.initTasks()

  # Load disk icon
  let iconPath = "assets/icons/Disk-HD-Apple-icon.png"
  result.diskIcon = result.window.loadImage(iconPath)
  if result.diskIcon.isNil:
    warn "Failed to load disk icon"
  else:
    info "Disk icon loaded"

  # Initialize disk info (no scan needed)
  result.diskInfo = getDiskSpaceInfo()

  # Update native toolbar disk info labels after UI initialization
  when defined(macosx):
    updateDiskInfoLabels()

  info "UI initialized"

proc destroyUI*(ui: UI) =
  ## Clean up UI resources
  for app in ui.apps:
    if app.task != nil:
      app.task.closeChannel()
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
    info "Theme updated"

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
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32
  let s = ui.scale
  when defined(macosx):
    let startY = 20.0 * s  # Same as left/right padding on macOS
  else:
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

    # Draw status based on state
    let statusX = margin + 120.0 * s
    let statusY = currentY + currentItemHeight / 2
    
    if app.task != nil and app.task.isScanning:
      # Show "scanning..." with spinner
      win.drawText(statusX, statusY + 3.0 * s, "scanning...", 12.0 * s, "default", ui.theme.textMuted)
      # Draw spinner
      let spinnerX = statusX + 70.0 * s
      let spinnerY = statusY - 6.0 * s
      let progress = (epochTime() mod 1.0).float32
      win.drawSpinner(spinnerX, spinnerY, 12.0 * s, progress, ui.theme.accent)
    elif app.status == "Nothing found":
      # Show "Nothing found" in muted color
      win.drawText(statusX, statusY + 3.0 * s, app.status, 12.0 * s, "default", ui.theme.textMuted)
    elif app.status.len > 0 and app.task != nil and app.task.cache.len > 0:
      # Show cache size - calculate total from cache entries
      var totalSize: int64 = 0
      for entry in app.task.cache:
        totalSize += entry.size
      let sizeText = fileSizeHumanReadable(totalSize)
      win.drawText(statusX, statusY + 3.0 * s, sizeText, 12.0 * s, "default", ui.theme.textPrimary)
      
      # Draw trash icon and chevron on the right
      let iconY = currentY + currentItemHeight / 2 - 10.0 * s
      let trashX = w - margin - 60.0 * s
      let chevronX = w - margin - 30.0 * s
      
      # Use hover color if hovering
      let trashColor = if ui.hoverTrashIndex == i: ui.theme.accent else: ui.theme.textMuted
      let chevronColor = if ui.hoverArrowIndex == i: ui.theme.accent else: ui.theme.textMuted
      
      win.drawTrashIcon(trashX, iconY, 20.0 * s, trashColor)
      # Show different chevron based on expanded state
      if app.expanded:
        win.drawChevronDown(chevronX, iconY, 20.0 * s, chevronColor)
      else:
        win.drawChevronRight(chevronX, iconY, 20.0 * s, chevronColor)
      
      # Draw expanded details if expanded
      if app.expanded and app.task.cache.len > 0:
        let expandedY = currentY + currentItemHeight
        let expandedItemHeight = 22.0 * s
        let detailFontSize = 11.0 * s
        let pathStartX = margin + 30.0 * s
        let sizePadding = 20.0 * s
        
        # Check if cache has changed and needs recalculation
        let currentCacheVersion = app.task.cache.len
        if currentCacheVersion != ui.apps[i].cacheVersion:
          # Recalculate display data and cache it
          ui.apps[i].cacheVersion = currentCacheVersion
          ui.apps[i].cachedDisplayPaths.setLen(0)
          ui.apps[i].cachedSizeTexts.setLen(0)
          ui.apps[i].cachedMaxPathWidth = 0.0
          
          for entry in app.task.cache:
            let sizeText = fileSizeHumanReadable(entry.size)
            ui.apps[i].cachedSizeTexts.add(sizeText)
            
            # Truncate path if too long
            var displayPath = entry.dir
            if displayPath.len > 50:
              displayPath = "..." & displayPath[^47..^1]
            ui.apps[i].cachedDisplayPaths.add(displayPath)
            
            let pathWidth = win.measureText(displayPath, detailFontSize, "default")
            if pathWidth > ui.apps[i].cachedMaxPathWidth:
              ui.apps[i].cachedMaxPathWidth = pathWidth
        
        # Calculate size column X position (aligned after longest path)
        let sizeColumnX = pathStartX + ui.apps[i].cachedMaxPathWidth + sizePadding
        
        # Draw separator line
        win.strokeColor(ui.theme.separator)
        win.strokeWidth(1.0 * s)
        win.beginPath()
        win.moveTo(margin + 15.0 * s, expandedY)
        win.lineTo(w - margin - 15.0 * s, expandedY)
        win.stroke()
        
        # Draw paths and sizes with alignment using cached values
        var detailY = expandedY + 4.0 * s
        for j in 0 ..< ui.apps[i].cachedDisplayPaths.len:
          win.drawText(pathStartX, detailY + expandedItemHeight / 2, ui.apps[i].cachedDisplayPaths[j], detailFontSize, "default", ui.theme.textSecondary)
          win.drawText(sizeColumnX, detailY + expandedItemHeight / 2, ui.apps[i].cachedSizeTexts[j], detailFontSize, "default", ui.theme.textMuted)
          
          detailY += expandedItemHeight
        
        currentY += (app.task.cache.len.float32 * expandedItemHeight) + 8.0 * s
    elif app.status.len > 0:
      win.drawText(statusX, statusY + 3.0 * s, app.status, 12.0 * s, "default", ui.theme.textMuted)

    # Draw separator line between items (except for last)
    if i < ui.apps.len - 1 and app.fadeOutAnim < 1.0:
      let separatorY = currentY + currentItemHeight - 1.0 * s
      win.strokeColor(ui.theme.separator)
      win.strokeWidth(0.5 * s)
      win.beginPath()
      win.moveTo(margin + 10.0 * s, separatorY)
      win.lineTo(w - margin - 10.0 * s, separatorY)
      win.stroke()

    currentY += currentItemHeight

proc drawDiskInfo(ui: UI) =
  ## Draw disk space information with Storage header
  let win = ui.window
  let w = ui.fbWidth.float32
  let s = ui.scale
  let margin = 40.0 * s

  # Draw "Storage" header (aligned with disk icon left edge)
  win.drawText(margin, 35.0 * s, "Storage", 18.0 * s, "default", ui.theme.textSecondary)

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
  let w = ui.fbWidth.float32
  let s = ui.scale

  let btnW = 120.0 * s
  let btnH = 36.0 * s
  let btnX = w / 2 - btnW / 2
  let btnY = 70.0 * s

  # Draw button background with gradient
  let (btnColorTop, btnColorBottom) = case ui.buttonState
    of bsNormal:
      # Create lighter top color for gradient effect
      let top = glfw_nanovg.Color(
        r: min(1.0, ui.theme.buttonBackground.r + 0.1),
        g: min(1.0, ui.theme.buttonBackground.g + 0.1),
        b: min(1.0, ui.theme.buttonBackground.b + 0.1),
        a: ui.theme.buttonBackground.a
      )
      (top, ui.theme.buttonBackground)
    of bsHover:
      let top = glfw_nanovg.Color(
        r: min(1.0, ui.theme.buttonBackgroundHover.r + 0.1),
        g: min(1.0, ui.theme.buttonBackgroundHover.g + 0.1),
        b: min(1.0, ui.theme.buttonBackgroundHover.b + 0.1),
        a: ui.theme.buttonBackgroundHover.a
      )
      (top, ui.theme.buttonBackgroundHover)
    of bsPressed:
      let top = glfw_nanovg.Color(
        r: min(1.0, ui.theme.buttonBackgroundPressed.r + 0.1),
        g: min(1.0, ui.theme.buttonBackgroundPressed.g + 0.1),
        b: min(1.0, ui.theme.buttonBackgroundPressed.b + 0.1),
        a: ui.theme.buttonBackgroundPressed.a
      )
      (top, ui.theme.buttonBackgroundPressed)

  win.drawRoundedRectGradient(btnX, btnY, btnW, btnH, 6.0 * s, btnColorTop, btnColorBottom)

  # Draw button text
  let btnText = case ui.appState
    of asScan: "Scan"
    of asScanning: "Scanning..."
    of asClean: "Clean"

  win.drawText(btnX + btnW / 2, btnY + btnH / 2, btnText, 14.0 * s, "default", ui.theme.textPrimary, alignCenter = true)

proc drawAboutDialog(ui: UI) =
  ## Draw the About dialog
  if ui.aboutDialog == adsHidden:
    return

  let win = ui.window
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32
  let s = ui.scale

  # Dialog dimensions
  let dialogW = 320.0 * s
  let dialogH = 200.0 * s
  let dialogX = (w - dialogW) / 2
  let dialogY = (h - dialogH) / 2
  let cornerRadius = 12.0 * s

  # Draw semi-transparent overlay
  let alpha = ui.aboutDialogAnim * ui.theme.overlay.a
  let overlayColor = glfw_nanovg.Color(r: ui.theme.overlay.r, g: ui.theme.overlay.g, b: ui.theme.overlay.b, a: alpha)
  win.fillColor(overlayColor)
  win.beginPath()
  win.rect(0, 0, w, h)
  win.fill()

  # Draw dialog background with shadow
  let shadowOffset = 4.0 * s * ui.aboutDialogAnim
  win.fillColor(glfw_nanovg.Color(r: 0, g: 0, b: 0, a: 0.15 * ui.aboutDialogAnim))
  win.beginPath()
  win.roundedRect(dialogX + shadowOffset, dialogY + shadowOffset, dialogW, dialogH, cornerRadius)
  win.fill()

  # Draw dialog background
  win.fillColor(ui.theme.dialogBackground)
  win.beginPath()
  win.roundedRect(dialogX, dialogY, dialogW, dialogH, cornerRadius)
  win.fill()

  # Draw border
  win.strokeColor(ui.theme.border)
  win.strokeWidth(1.0 * s)
  win.beginPath()
  win.roundedRect(dialogX, dialogY, dialogW, dialogH, cornerRadius)
  win.stroke()

  # Draw app icon placeholder (circle)
  win.fillColor(ui.theme.rowBackgroundAlt)
  win.beginPath()
  win.circle(dialogX + dialogW/2, dialogY + 55.0 * s, 32.0 * s)
  win.fill()

  # Draw emoji icon
  win.fillColor(ui.theme.textPrimary)
  win.drawText(dialogX + dialogW/2 - 12.0 * s, dialogY + 65.0 * s, "🧹", 28.0 * s, "default", ui.theme.textPrimary)

  # Draw app name
  win.fillColor(ui.theme.textPrimary)
  let appName = "MacDevCleaner"
  win.drawText(dialogX + dialogW/2, dialogY + 105.0 * s, appName, 20.0 * s, "default", ui.theme.textPrimary, alignCenter = true)

  # Draw version
  win.fillColor(ui.theme.textMuted)
  let versionText = "Version " & ui.appVersion
  win.drawText(dialogX + dialogW/2, dialogY + 125.0 * s, versionText, 13.0 * s, "default", ui.theme.textMuted, alignCenter = true)

  # Draw copyright
  win.fillColor(ui.theme.textMuted)
  let copyrightText = "© 2024 MacDevCleaner"
  win.drawText(dialogX + dialogW/2, dialogY + 150.0 * s, copyrightText, 10.0 * s, "default", ui.theme.textMuted, alignCenter = true)

  # Draw OK button
  let btnW = 100.0 * s
  let btnH = 32.0 * s
  let btnX = dialogX + (dialogW - btnW) / 2
  let btnY = dialogY + dialogH - 48.0 * s

  # Button background
  win.fillColor(ui.theme.buttonBackground)
  win.beginPath()
  win.roundedRect(btnX, btnY, btnW, btnH, 6.0 * s)
  win.fill()
  win.strokeColor(ui.theme.border)
  win.strokeWidth(0.5 * s)
  win.beginPath()
  win.roundedRect(btnX, btnY, btnW, btnH, 6.0 * s)
  win.stroke()

  # Button text
  win.fillColor(ui.theme.textPrimary)
  win.drawText(btnX + btnW/2, btnY + 16.0 * s, "OK", 13.0 * s, "default", ui.theme.textPrimary, alignCenter = true)

proc updateAboutDialogAnimation(ui: UI) =
  ## Update About dialog animation
  case ui.aboutDialog
  of adsVisible:
    if ui.aboutDialogAnim < 1.0:
      ui.aboutDialogAnim += 0.15
      if ui.aboutDialogAnim > 1.0:
        ui.aboutDialogAnim = 1.0
  of adsClosing:
    ui.aboutDialogAnim -= 0.15
    if ui.aboutDialogAnim <= 0.0:
      ui.aboutDialogAnim = 0.0
      ui.aboutDialog = adsHidden
  of adsHidden:
    discard

proc showAboutDialog*(ui: UI) =
  ## Show the About dialog
  ui.aboutDialog = adsVisible
  ui.aboutDialogAnim = 0.0

proc closeAboutDialog(ui: UI) =
  ## Close the About dialog
  ui.aboutDialog = adsClosing

proc handleAboutDialogClick(ui: UI, x, y: float32): bool =
  ## Handle clicks on About dialog
  if ui.aboutDialog != adsVisible:
    return false

  let s = ui.scale
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32
  let dialogW = 320.0 * s
  let dialogH = 200.0 * s
  let dialogX = (w - dialogW) / 2
  let dialogY = (h - dialogH) / 2
  let btnW = 100.0 * s
  let btnH = 32.0 * s
  let btnX = dialogX + (dialogW - btnW) / 2
  let btnY = dialogY + dialogH - 48.0 * s

  # Check if click is on OK button
  if x >= btnX and x <= btnX + btnW and y >= btnY and y <= btnY + btnH:
    ui.closeAboutDialog()
    return true

  # Check if click is outside dialog (close it)
  if x < dialogX or x > dialogX + dialogW or y < dialogY or y > dialogY + dialogH:
    ui.closeAboutDialog()
    return true

  return true

proc draw*(ui: UI) =
  ## Main draw function called every frame
  let win = ui.window
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32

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
  when not defined(macosx):
    ui.drawDiskInfo()
    ui.drawMainButton()
  ui.drawAppList()
  
  # ui.drawAboutDialog()

  # End NanoVG frame
  win.endFrame()

  # Swap buffers
  win.swapBuffers()

proc updateButtonState(ui: UI) =
  ## Update button hover/pressed state and handle clicks
  let s = ui.scale
  let w = ui.fbWidth.float32
  let margin = 20.0 * s
  
  let btnW = 120.0 * s
  let btnH = 36.0 * s
  let btnX = w / 2 - btnW / 2
  let btnY = 70.0 * s

  let mx = ui.window.mouseXScaled
  let my = ui.window.mouseYScaled

  # Check if mouse is over main button
  # Check About dialog first
  if ui.aboutDialog == adsVisible:
    if ui.window.mouseReleased:
      if ui.handleAboutDialogClick(mx, my):
        return
    # Don't process other clicks when dialog is open
    ui.buttonState = bsNormal
    ui.hoverTrashIndex = -1
    ui.hoverArrowIndex = -1
    return

  let overButton = mx >= btnX and mx <= btnX + btnW and my >= btnY and my <= btnY + btnH

  # Check if mouse is over any list item buttons
  var overListItem = false
  when defined(macosx):
    let startY = 20.0 * s
  else:
    let startY = 140.0 * s
  let itemHeight = 34.0 * s
  let containerWidth = w - margin * 2
  
  var currentY = startY + 8.0 * s
  for i, app in ui.apps:
    if app.fadeOutAnim >= 1.0:
      continue
    
    let fadeScale = if app.fadeOutAnim < -900.0 or app.fadeOutAnim < 0.0:
      1.0
    else:
      let t = 1.0 - app.fadeOutAnim
      t * t
    
    let currentItemHeight = itemHeight * fadeScale
    if currentItemHeight < 1.0:
      continue
    
    # Check if this app has cache (has icons)
    if app.task != nil and app.task.cache.len > 0:
      let iconY = currentY + currentItemHeight / 2 - 10.0 * s
      let trashX = w - margin - 60.0 * s
      let chevronX = w - margin - 30.0 * s
      
      # Check trash icon (20x20)
      if mx >= trashX and mx <= trashX + 20.0 * s and my >= iconY and my <= iconY + 20.0 * s:
        overListItem = true
        ui.hoverTrashIndex = i
        if not ui.lastCursorWasHand:
          ui.window.setCursor(csHand)
          ui.lastCursorWasHand = true
        if ui.window.mouseReleased:
          # Start clean for this app
          if app.task != nil:
            app.task.startCleanAsync()
      # Check chevron icon (20x20)
      elif mx >= chevronX and mx <= chevronX + 20.0 * s and my >= iconY and my <= iconY + 20.0 * s:
        overListItem = true
        ui.hoverArrowIndex = i
        if not ui.lastCursorWasHand:
          ui.window.setCursor(csHand)
          ui.lastCursorWasHand = true
        if ui.window.mouseReleased:
          # Toggle expanded state
          ui.apps[i].expanded = not ui.apps[i].expanded
    
    # Calculate next item Y position, accounting for expanded state
    currentY += currentItemHeight
    if app.expanded and app.task != nil and app.task.cache.len > 0:
      let expandedItemHeight = 22.0 * s
      currentY += (app.task.cache.len.float32 * expandedItemHeight) + 8.0 * s
  
  # Reset hover indices if not over list items
  if not overListItem:
    ui.hoverTrashIndex = -1
    ui.hoverArrowIndex = -1

  if overButton:
    # Set hand cursor on hover
    if not ui.lastCursorWasHand:
      ui.window.setCursor(csHand)
      ui.lastCursorWasHand = true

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
  elif not overListItem:
    ui.buttonState = bsNormal
    # Reset cursor
    if ui.lastCursorWasHand:
      ui.window.setCursor(csArrow)
      ui.lastCursorWasHand = false

proc updateWindowSize(ui: UI) =
  ## Update window dimensions from framebuffer
  let (fbw, fbh) = ui.window.getFramebufferSize()
  ui.fbWidth = fbw.int32
  ui.fbHeight = fbh.int32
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
    ui.updateAboutDialogAnimation()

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
  when defined(macosx):
    updateToolbarButton(tbsScanning)
  ui.scanStartTime = epochTime()
  ui.scanProgress = 0.0
  ui.pendingScans.clear()
  for app in ui.apps.mitems:
    if app.detected and app.task != nil:
      app.status = "scanning..."
      ui.pendingScans.incl(app.name)
      app.task.scan()

proc cleanAll*(ui: UI) =
  ## Start cleaning all apps
  for app in ui.apps.mitems:
    if app.detected and app.task != nil and app.task.cache.len > 0:
      app.task.startCleanAsync()
  # Reset to scan state after clean
  ui.appState = asScan
  when defined(macosx):
    updateToolbarButton(tbsScan)
