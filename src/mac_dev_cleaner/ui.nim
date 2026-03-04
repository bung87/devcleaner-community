import std/[times, sets, os, strutils]
import ./[task, disk_info, macos_utils, constants, filesize, scanner, config_parser, types, utils, theme, native_toolbar, fonts, readme_summarizer]
import chronicles
import pixie except Color
import nanovg
import ./glfw_nanovg
import ./rendering

type
  AboutDialogState = enum
    adsHidden
    adsVisible
    adsClosing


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
    expandAnim: float32  # 0.0 = collapsed, 1.0 = expanded, for smooth animation
    fadeOutAnim: float32  # -999.0 = inactive, -N = delay N seconds, 0.0-1.0 = fading, > 1.0 = done
    duration: float32  # Scan duration in seconds
    # Cached display data for details (to avoid measuring text every frame)
    cachedDisplayPaths: seq[string]
    cachedSizeTexts: seq[string]
    cachedLastAccessed: seq[string]
    cachedProjectDir: seq[string]  # Project directories for description lookup
    cachedMaxPathWidth: float32
    cacheVersion: int  # Incremented when cache changes to trigger recalculation

  # Info dialog for showing project description
  InfoDialogState = enum
    idsHidden
    idsVisible
    idsClosing

  InfoDialog = object
    state: InfoDialogState
    anim: float32  # Animation progress 0.0-1.0
    projectPath: string
    description: string
    closeButtonHovered: bool  # Track hover state for close button

  # Confirmation dialog for trash actions
  ConfirmDialogState = enum
    cdsHidden
    cdsVisible
    cdsClosing

  ConfirmDialog = object
    state: ConfirmDialogState
    anim: float32  # Animation progress 0.0-1.0
    title: string
    message: string
    itemPath: string
    itemSize: int64
    appIndex: int
    pathIndex: int
    onConfirm: proc()  # Callback when confirmed
    confirmButtonHovered: bool
    cancelButtonHovered: bool

  ButtonState* = enum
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
    hoverInfoPathIndex: int  # Index of the path item being hovered for info (-1 if none)
    hoverInfoAppIndex: int  # Index of the app being hovered for info (-1 if none)
    hoverTrashPathIndex: int  # Index of the path item for trash (-1 if none)
    hoverTrashAppIndex: int  # Index of the app for trash (-1 if none)
    aboutDialog: AboutDialogState
    aboutDialogAnim: float32  # Animation progress 0.0-1.0
    infoDialog: InfoDialog  # Dialog for showing project description
    confirmDialog: ConfirmDialog  # Dialog for trash confirmation
    appVersion: string
    theme: ThemeColors
    isDarkMode: bool
    lastThemeCheck: float64
    fbWidth: int32       # Framebuffer width (actual pixels for Retina)
    fbHeight: int32      # Framebuffer height (actual pixels for Retina)
    scale: float32
    iconSize: int32
    diskIcon: nanovg.Image  # Disk icon image
    lastCursorWasHand: bool  # Track last cursor state to avoid redundant cursor calls

# Forward declarations
proc draw*(ui: UI)
proc updateAnimations(ui: UI)
proc initTasks(ui: UI)
proc scanAll*(ui: UI)
proc cleanAll*(ui: UI)

proc drawSpinner*(vg: NVGContext, x, y, size: float32, progress: float32, col: glfw_nanovg.Color) =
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

    vg.fillColor(segmentColor)
    vg.beginPath()
    vg.circle(sx, sy, size * 0.08)
    vg.fill()

proc drawTrashIcon*(vg: NVGContext, x, y, size: float32, col: glfw_nanovg.Color) =
  ## Draw a trash can icon at position (x, y)
  let s = size / 24.0  # Scale factor based on 24x24 viewBox

  vg.strokeColor(col)
  vg.strokeWidth(1.5 * s)
  vg.lineCap(lcjRound)
  vg.lineJoin(lcjRound)

  # Trash can body
  vg.beginPath()
  vg.moveTo(x + 6*s, y + 8*s)
  vg.lineTo(x + 6*s, y + 20*s)
  vg.lineTo(x + 18*s, y + 20*s)
  vg.lineTo(x + 18*s, y + 8*s)
  vg.stroke()

  # Trash can lid
  vg.beginPath()
  vg.moveTo(x + 4*s, y + 6*s)
  vg.lineTo(x + 20*s, y + 6*s)
  vg.stroke()

  # Lid handle
  vg.beginPath()
  vg.moveTo(x + 10*s, y + 6*s)
  vg.lineTo(x + 10*s, y + 3*s)
  vg.lineTo(x + 14*s, y + 3*s)
  vg.lineTo(x + 14*s, y + 6*s)
  vg.stroke()

  # Vertical lines inside
  vg.beginPath()
  vg.moveTo(x + 10*s, y + 10*s)
  vg.lineTo(x + 10*s, y + 16*s)
  vg.moveTo(x + 14*s, y + 10*s)
  vg.lineTo(x + 14*s, y + 16*s)
  vg.stroke()

proc drawInfoIcon*(vg: NVGContext, x, y, size: float32, col: glfw_nanovg.Color) =
  ## Draw an info icon (circle with 'i') at position (x, y)
  let s = size / 24.0  # Scale factor based on 24x24 viewBox
  let centerX = x + 12*s
  let centerY = y + 12*s
  let radius = 10*s

  # Draw circle
  vg.strokeColor(col)
  vg.strokeWidth(1.5 * s)
  vg.beginPath()
  vg.circle(centerX, centerY, radius)
  vg.stroke()

  # Draw 'i' dot
  vg.fillColor(col)
  vg.beginPath()
  vg.circle(centerX, centerY - 4*s, 1.5*s)
  vg.fill()

  # Draw 'i' stem
  vg.fillColor(col)
  vg.beginPath()
  vg.rect(centerX - 1*s, centerY - 1*s, 2*s, 6*s)
  vg.fill()

proc drawChevronDown*(vg: NVGContext, x, y, size: float32, col: glfw_nanovg.Color) =
  ## Draw a chevron down icon at position (x, y)
  let s = size / 24.0

  vg.strokeColor(col)
  vg.strokeWidth(2.0 * s)
  vg.lineCap(lcjRound)
  vg.lineJoin(lcjRound)

  vg.beginPath()
  vg.moveTo(x + 6*s, y + 9*s)
  vg.lineTo(x + 12*s, y + 15*s)
  vg.lineTo(x + 18*s, y + 9*s)
  vg.stroke()

proc drawChevronRight*(vg: NVGContext, x, y, size: float32, col: glfw_nanovg.Color) =
  ## Draw a chevron right icon at position (x, y)
  let s = size / 24.0

  vg.strokeColor(col)
  vg.strokeWidth(2.0 * s)
  vg.lineCap(lcjRound)
  vg.lineJoin(lcjRound)

  vg.beginPath()
  vg.moveTo(x + 9*s, y + 6*s)
  vg.lineTo(x + 15*s, y + 12*s)
  vg.lineTo(x + 9*s, y + 18*s)
  vg.stroke()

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
        if app.name == data.name:
          ui.apps[i].status = data.info
          break

    task.onTaskState = proc(state: TaskState) =
      if state.status == tsDone:
        case state.taskType
        of ttScan:
          var needFadeOut: seq[int] = @[]  # Collect indices of apps to fade out
          for i, app in ui.apps:
            if app.name == state.name:
              ui.apps[i].duration = state.duration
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
          ui.pendingScans.excl(state.name)
          if ui.pendingScans.len == 0 and ui.appState == asScanning:
            ui.appState = asClean
            when defined(macosx):
              updateToolbarButton(tbsClean)
              playCompletionSound()
        of ttClean:
          for i, app in ui.apps:
            if app.name == state.name:
              ui.apps[i].status = "cleaned"
              # Clear the cache so trash icon disappears
              if ui.apps[i].task != nil:
                ui.apps[i].task.cache.setLen(0)
              break
          ui.diskInfo = getDiskSpaceInfo()

    ui.apps.add(AppEntry(name: config.name, status: "", detected: true, task: task, expanded: false, expandAnim: 0.0, fadeOutAnim: -999.0))

# Global UI reference for macOS native toolbar callbacks
when defined(macosx):
  var gUIInstance: UI = nil
  
  proc toolbarScanCallback() {.cdecl.} =
    if gUIInstance != nil and gUIInstance.appState == asScan:
      gUIInstance.scanAll()
  
  proc toolbarCleanCallback() {.cdecl.} =
    debug "Toolbar clean callback triggered", appState = gUIInstance.appState
    assert gUIInstance != nil, "gUIInstance should not be nil during toolbar callback"
    if gUIInstance.appState != asClean:
      debug "Clean callback ignored - not in clean state", state = gUIInstance.appState
      return
    
    # Calculate total size to clean
    var totalSize: int64 = 0
    var totalItems = 0
    for app in gUIInstance.apps:
      if app.detected and app.task != nil:
        for item in app.task.cache:
          totalSize += item.size
          totalItems += 1
    
    debug "Total size to clean", totalSize = totalSize
    if totalSize == 0:
      info "No items to clean"
      return
    
    # Show custom confirmation dialog
    let totalSizeStr = fileSizeHumanReadable(totalSize)
    debug "Showing clean confirmation dialog", size = totalSizeStr
    gUIInstance.confirmDialog.title = "Clean All"
    gUIInstance.confirmDialog.message = $totalItems & " items (" & totalSizeStr & ")"
    gUIInstance.confirmDialog.itemPath = ""  # Empty indicates full clean
    gUIInstance.confirmDialog.itemSize = totalSize
    gUIInstance.confirmDialog.appIndex = -1  # -1 indicates all apps
    gUIInstance.confirmDialog.pathIndex = -1  # -1 indicates full clean
    gUIInstance.confirmDialog.state = cdsVisible
    gUIInstance.confirmDialog.anim = 0.0

proc newUI*(width, height: int32): UI =
  ## Create a new UI instance with GLFW window and NanoVG context
  result = UI(
    fbWidth: width,
    fbHeight: height,
    scale: 1.0,
    iconSize: BaseIconSize,
    hoverTrashIndex: -1,
    hoverArrowIndex: -1,
    hoverInfoPathIndex: -1,
    hoverInfoAppIndex: -1,
    hoverTrashPathIndex: -1,
    hoverTrashAppIndex: -1,
    aboutDialog: adsHidden,
    aboutDialogAnim: 0.0,
    infoDialog: InfoDialog(state: idsHidden),
    appVersion: Version,
    isDarkMode: true,  # Default to dark mode
    lastThemeCheck: epochTime(),
    appState: asScan,
    lastCursorWasHand: false
  )
  
  # Initialize theme (force dark theme for testing)
  result.theme = getCurrentTheme()

  # Create window using glfw_nanovg wrapper
  result.window = glfw_nanovg.createWindow(width, height, AppName, resizable = true)
  result.window.setupCallbacks()

  # Setup native macOS toolbar
  when defined(macosx):
    gUIInstance = result
    let nativeHandle = result.window.getNativeHandle()
    assert nativeHandle != nil, "Failed to get native window handle for toolbar"
    setupNativeToolbar(nativeHandle, cast[pointer](toolbarScanCallback), cast[pointer](toolbarCleanCallback))
    debug "Native toolbar setup complete"

  # Initialize tasks
  result.initTasks()


  # Load disk icon
  let iconPath = getAppAssetsDir() / "/icons/Disk-HD-Apple-icon.png"
  result.diskIcon = result.window.loadImage(iconPath)
  assert result.diskIcon != nanovg.NoImage

  # Initialize disk info (no scan needed)
  result.diskInfo = getDiskSpaceInfo()

  # Update native toolbar disk info labels after UI initialization
  when defined(macosx):
    updateDiskInfoLabels()

  debug "UI initialized"

proc destroyUI*(ui: UI) =
  ## Clean up UI resources
  for app in ui.apps:
    if app.task != nil:
      app.task.closeChannel()
  if ui.diskIcon != nanovg.NoImage:
    ui.window.vg.deleteImage(ui.diskIcon)
    ui.diskIcon = nanovg.NoImage
  if ui.window != nil:
    ui.window.destroy()

proc updateTheme(ui: UI) =
  ## Update theme based on system dark mode
  let newDarkMode = isDarkMode()
  if newDarkMode != ui.isDarkMode:
    ui.isDarkMode = newDarkMode
    ui.theme = getCurrentTheme()
    debug "Theme updated"

proc updateAnimations(ui: UI) =
  ## Update all animations (fade-out and expand/collapse)
  ## Supports staggered delays: negative values = delay in seconds
  ## -999.0 = inactive (never fade)
  const frameTime = 1.0 / 60.0  # Assume 60 FPS
  const inactiveThreshold = -900.0  # Values below this are considered inactive
  const expandSpeed = 0.15  # Expand/collapse animation speed (0-1 per frame)
  var i = 0
  while i < ui.apps.len:
    # Update fade-out animation
    let fadeAnim = ui.apps[i].fadeOutAnim
    if fadeAnim < inactiveThreshold:
      # Inactive, do nothing
      discard
    elif fadeAnim < 0.0:
      # Count down delay (between -900.0 and 0.0)
      ui.apps[i].fadeOutAnim += frameTime
      if ui.apps[i].fadeOutAnim >= 0.0:
        ui.apps[i].fadeOutAnim = 0.0  # Start fade
    elif fadeAnim >= 0.0 and fadeAnim < 1.0:
      # Active fading - 400ms duration at 60fps = ~24 frames
      # 1.0 / 24 = 0.042, using 0.04 for smooth 400ms fade
      ui.apps[i].fadeOutAnim += 0.04
      if ui.apps[i].fadeOutAnim >= 1.0:
        # Remove from list when fully faded
        ui.apps.delete(i)
        continue
    
    # Update expand/collapse animation
    let targetExpand = if ui.apps[i].expanded: 1.0 else: 0.0
    if ui.apps[i].expandAnim < targetExpand:
      ui.apps[i].expandAnim += expandSpeed
      if ui.apps[i].expandAnim > targetExpand:
        ui.apps[i].expandAnim = targetExpand
    elif ui.apps[i].expandAnim > targetExpand:
      ui.apps[i].expandAnim -= expandSpeed
      if ui.apps[i].expandAnim < targetExpand:
        ui.apps[i].expandAnim = targetExpand
    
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
  drawRoundedRect(win.vg, margin, startY, containerWidth, containerHeight, 10.0 * s, ui.theme.listBackground)

  # Draw list header
  let headerHeight = 24.0 * s
  let headerY = startY + headerHeight / 2 + 6.0 * s

  # Draw header text
  drawText(win.vg, margin + 15.0 * s, headerY, "App", 12.0 * s, ui.theme.subtitle, InterFontHandles[ifBold])
  drawText(win.vg, margin + 120.0 * s, headerY, "Status", 12.0 * s, ui.theme.subtitle, InterFontHandles[ifBold])
  let durationHeaderWidth = measureText(win.vg, "Duration", 12.0 * s, InterFontHandles[ifBold])
  let durationHeaderX = w - margin - 90.0 * s - durationHeaderWidth
  drawText(win.vg, durationHeaderX, headerY, "Duration", 12.0 * s, ui.theme.subtitle, InterFontHandles[ifBold])

  # Draw underline
  win.vg.strokeColor(ui.theme.separator)
  win.vg.strokeWidth(1.0 * s)
  win.vg.beginPath()
  win.vg.moveTo(margin + 10.0 * s, startY + headerHeight + 4.0 * s)
  win.vg.lineTo(w - margin - 10.0 * s, startY + headerHeight + 4.0 * s)
  win.vg.stroke()

  # Calculate total content height for scrolling
  var totalContentHeight = 0.0
  for app in ui.apps:
    if app.fadeOutAnim >= 1.0:
      continue
    let fadeScale = if app.fadeOutAnim < -900.0 or app.fadeOutAnim < 0.0:
      1.0
    else:
      let t = 1.0 - app.fadeOutAnim
      t * t
    let currentItemHeight = itemHeight * fadeScale
    if currentItemHeight >= 1.0:
      totalContentHeight += currentItemHeight
      # Add full expanded content height (not animated) for stable scroll bounds
      if app.expanded and app.task != nil and app.task.cache.len > 0:
        let expandedItemHeight = 22.0 * s
        totalContentHeight += app.task.cache.len.float32 * expandedItemHeight + 8.0 * s

  # Calculate visible content area (below header)
  let listContentStart = startY + headerHeight + 8.0 * s
  let listContentHeight = containerHeight - headerHeight - 16.0 * s

  # Clamp scroll offset
  let maxScroll = max(0.0, totalContentHeight - listContentHeight)
  ui.scrollOffset = clamp(ui.scrollOffset, 0.0, maxScroll)

  # Set up scissor for list content area (clip items outside visible area)
  win.vg.save()
  win.vg.scissor(margin, listContentStart, containerWidth, listContentHeight)

  # Draw list items with scroll offset
  var currentY = listContentStart - ui.scrollOffset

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

    # Calculate full expanded height for scroll tracking (not animated)
    var fullExpandedHeight = 0.0
    var expandedHeight = 0.0
    if app.expanded and app.task != nil and app.task.cache.len > 0:
      let expandedItemHeight = 22.0 * s
      fullExpandedHeight = app.task.cache.len.float32 * expandedItemHeight + 8.0 * s
      expandedHeight = fullExpandedHeight * app.expandAnim
    
    # Skip if item is completely outside visible area (using full height for culling)
    # This ensures we don't skip items where only the expanded content is visible
    let totalItemHeight = currentItemHeight + fullExpandedHeight
    if currentY + totalItemHeight < listContentStart or currentY > listContentStart + listContentHeight:
      currentY += currentItemHeight + fullExpandedHeight
      continue

    # Draw alternating row background (full width, no side margins)
    if i mod 2 == 0:
      win.vg.fillColor(ui.theme.rowBackgroundAlt)
      win.vg.beginPath()
      win.vg.rect(margin, currentY, containerWidth, currentItemHeight)
      win.vg.fill()

    # Draw app name (vertically centered)
    drawText(win.vg, margin + 15.0 * s, currentY + currentItemHeight / 2, app.name, 13.0 * s, ui.theme.textPrimary, InterFontHandles[ifRegular])

    # Draw status based on state
    let statusX = margin + 120.0 * s
    let statusY = currentY + currentItemHeight / 2
    
    if app.task != nil and app.task.isScanning:
      # Show "scanning..." with spinner
      drawText(win.vg, statusX, statusY, "scanning...", 12.0 * s, ui.theme.textPrimary, InterFontHandles[ifRegular])
      # Draw spinner
      let spinnerX = statusX + 70.0 * s
      let spinnerY = statusY - 6.0 * s
      let progress = (epochTime() mod 1.0).float32
      drawSpinner(win.vg, spinnerX, spinnerY, 12.0 * s, progress, ui.theme.accent)
    elif app.status == "Nothing found":
      # Show "Nothing found"
      drawText(win.vg, statusX, statusY, app.status, 12.0 * s, ui.theme.textPrimary, InterFontHandles[ifRegular])
      # Draw duration if available
      if app.duration > 0:
        let durationStr = formatFloat(app.duration, ffDecimal, 1) & "s"
        let durationWidth = measureText(win.vg, durationStr, 12.0 * s, InterFontHandles[ifRegular])
        let durationX = w - margin - 90.0 * s - durationWidth
        drawText(win.vg, durationX, statusY, durationStr, 12.0 * s, ui.theme.textMuted, InterFontHandles[ifRegular])
    elif app.status.len > 0 and app.task != nil and app.task.cache.len > 0:
      # Show cache size - calculate total from cache entries
      var totalSize: int64 = 0
      for entry in app.task.cache:
        totalSize += entry.size
      let sizeText = fileSizeHumanReadable(totalSize)
      drawText(win.vg, statusX, statusY, sizeText, 12.0 * s, ui.theme.textPrimary, InterFontHandles[ifRegular])
      # Draw duration if available
      if app.duration > 0:
        let durationStr = formatFloat(app.duration, ffDecimal, 1) & "s"
        let durationWidth = measureText(win.vg, durationStr, 12.0 * s, InterFontHandles[ifRegular])
        let durationX = w - margin - 90.0 * s - durationWidth
        drawText(win.vg, durationX, statusY, durationStr, 12.0 * s, ui.theme.textMuted, InterFontHandles[ifRegular])
      
      # Draw trash icon and chevron on the right
      let iconY = currentY + currentItemHeight / 2 - 10.0 * s
      let trashX = w - margin - 60.0 * s
      let chevronX = w - margin - 30.0 * s
      
      # Use hover color if hovering
      let trashColor = if ui.hoverTrashIndex == i: ui.theme.accent else: ui.theme.textMuted
      let chevronColor = if ui.hoverArrowIndex == i: ui.theme.accent else: ui.theme.textMuted
      
      # Only show trash icon if there's something to clean
      if app.task != nil and app.task.cache.len > 0:
        drawTrashIcon(win.vg, trashX, iconY, 20.0 * s, trashColor)
      
      # Draw chevron with rotation animation based on expandAnim
      # expandAnim: 0.0 = right (collapsed), 1.0 = down (expanded)
      let chevronAngle = app.expandAnim * 90.0  # 0 to 90 degrees
      win.vg.save()
      win.vg.translate(chevronX + 10.0 * s, iconY + 10.0 * s)
      win.vg.rotate(chevronAngle * 3.14159 / 180.0)
      drawChevronRight(win.vg, -10.0 * s, -10.0 * s, 20.0 * s, chevronColor)
      win.vg.restore()
      
      # Draw expanded details with height animation
      if app.expandAnim > 0.0 and app.task.cache.len > 0:
        let expandedY = currentY + currentItemHeight
        let expandedItemHeight = 22.0 * s
        let detailFontSize = 11.0 * s
        let pathStartX = margin + 30.0 * s
        let sizePadding = 20.0 * s
        
        # Calculate total expanded height based on animation
        let totalExpandedHeight = (app.task.cache.len.float32 * expandedItemHeight + 8.0 * s) * app.expandAnim
        
        # Check if cache has changed and needs recalculation
        let currentCacheVersion = app.task.cache.len
        if currentCacheVersion != ui.apps[i].cacheVersion:
          # Recalculate display data and cache it
          ui.apps[i].cacheVersion = currentCacheVersion
          ui.apps[i].cachedDisplayPaths.setLen(0)
          ui.apps[i].cachedSizeTexts.setLen(0)
          ui.apps[i].cachedMaxPathWidth = 0.0
          ui.apps[i].cachedLastAccessed.setLen(0)
          ui.apps[i].cachedProjectDir.setLen(0)
          
          for entry in app.task.cache:
            let sizeText = fileSizeHumanReadable(entry.size)
            ui.apps[i].cachedSizeTexts.add(sizeText)
            
            # Truncate path if too long
            var displayPath = entry.name
            if displayPath.len > 50:
              displayPath = "..." & displayPath[^47..^1]
            ui.apps[i].cachedDisplayPaths.add(displayPath)
            
            # Format last accessed time (already formatted as relative time)
            ui.apps[i].cachedLastAccessed.add(entry.lastAccessed)
            
            # Cache project directory for description lookup
            let projectDir = parentDir(entry.name)
            ui.apps[i].cachedProjectDir.add(projectDir)
            
            let pathWidth = measureText(win.vg, displayPath, detailFontSize, InterFontHandles[ifRegular])
            if pathWidth > ui.apps[i].cachedMaxPathWidth:
              ui.apps[i].cachedMaxPathWidth = pathWidth
        
        # Calculate size column X position (aligned after longest path)
        let sizeColumnX = pathStartX + ui.apps[i].cachedMaxPathWidth + sizePadding
        let lastAccessedColumnX = sizeColumnX + 80.0 * s
        
        # Draw separator line with fade-in
        let separatorAlpha = app.expandAnim
        let sepColor = glfw_nanovg.Color(
          r: ui.theme.separator.r,
          g: ui.theme.separator.g,
          b: ui.theme.separator.b,
          a: separatorAlpha
        )
        win.vg.strokeColor(sepColor)
        win.vg.strokeWidth(1.0 * s)
        win.vg.beginPath()
        win.vg.moveTo(margin + 15.0 * s, expandedY)
        win.vg.lineTo(w - margin - 15.0 * s, expandedY)
        win.vg.stroke()
        
        # Clip the expanded content area for smooth animation
        # Ensure scissor doesn't overflow above listContentStart
        let scissorY = max(expandedY, listContentStart)
        let scissorHeight = max(0.0, totalExpandedHeight - (scissorY - expandedY))
        win.vg.save()
        win.vg.scissor(margin, scissorY, containerWidth, scissorHeight)
        
        # Draw paths, sizes, last accessed times, and action icons
        var detailY = expandedY + 4.0 * s
        for j in 0 ..< ui.apps[i].cachedDisplayPaths.len:
          # Fade in each row with stagger based on index
          let rowProgress = min(1.0, max(0.0, (app.expandAnim * app.task.cache.len.float32 - j.float32)))
          if rowProgress <= 0.0:
            break
          
          let rowAlpha = rowProgress
          let textColor = glfw_nanovg.Color(
            r: ui.theme.textSecondary.r,
            g: ui.theme.textSecondary.g,
            b: ui.theme.textSecondary.b,
            a: rowAlpha
          )
          let mutedColor = glfw_nanovg.Color(
            r: ui.theme.textMuted.r,
            g: ui.theme.textMuted.g,
            b: ui.theme.textMuted.b,
            a: rowAlpha
          )
          
          drawText(win.vg, pathStartX, detailY + expandedItemHeight / 2, ui.apps[i].cachedDisplayPaths[j], detailFontSize, textColor, InterFontHandles[ifRegular])
          drawText(win.vg, sizeColumnX, detailY + expandedItemHeight / 2, ui.apps[i].cachedSizeTexts[j], detailFontSize, mutedColor, InterFontHandles[ifRegular])
          drawText(win.vg, lastAccessedColumnX, detailY + expandedItemHeight / 2, ui.apps[i].cachedLastAccessed[j], detailFontSize, mutedColor, InterFontHandles[ifRegular])
          
          # Draw trash and info icons on the right (trash first, then info)
          let iconY = detailY + expandedItemHeight / 2 - 8.0 * s
          let trashX = w - margin - 60.0 * s
          let infoX = w - margin - 30.0 * s
          
          # Trash icon color (hover highlight)
          let trashColor = if ui.hoverTrashAppIndex == i and ui.hoverTrashPathIndex == j:
                             ui.theme.accent
                           else:
                             ui.theme.textMuted
          let trashColorWithAlpha = glfw_nanovg.Color(
            r: trashColor.r, g: trashColor.g, b: trashColor.b, a: rowAlpha
          )
          
          # Info icon color (hover highlight)
          let infoColor = if ui.hoverInfoAppIndex == i and ui.hoverInfoPathIndex == j: 
                            ui.theme.accent 
                          else: 
                            ui.theme.textMuted
          let infoColorWithAlpha = glfw_nanovg.Color(
            r: infoColor.r, g: infoColor.g, b: infoColor.b, a: rowAlpha
          )
          
          # Draw trash icon (first)
          drawTrashIcon(win.vg, trashX, iconY, 16.0 * s, trashColorWithAlpha)

          # Draw info icon (circle with 'i') (second)
          drawInfoIcon(win.vg, infoX, iconY, 16.0 * s, infoColorWithAlpha)
          
          detailY += expandedItemHeight
        
        win.vg.restore()
    elif app.status.len > 0:
      drawText(win.vg, statusX, statusY + 3.0 * s, app.status, 12.0 * s, ui.theme.textMuted, InterFontHandles[ifRegular])

    # Draw separator line between items (except for last)
    if i < ui.apps.len - 1 and app.fadeOutAnim < 1.0:
      let separatorY = currentY + currentItemHeight - 1.0 * s
      win.vg.strokeColor(ui.theme.separator)
      win.vg.strokeWidth(0.5 * s)
      win.vg.beginPath()
      win.vg.moveTo(margin + 10.0 * s, separatorY)
      win.vg.lineTo(w - margin - 10.0 * s, separatorY)
      win.vg.stroke()

    currentY += currentItemHeight + fullExpandedHeight

  # Restore scissor
  win.vg.restore()

  # Draw scrollbar if content exceeds visible area
  if totalContentHeight > listContentHeight:
    let scrollbarWidth = 6.0 * s
    let scrollbarX = w - margin - scrollbarWidth
    let scrollbarHeight = listContentHeight * (listContentHeight / totalContentHeight)
    let maxScrollbarY = listContentHeight - scrollbarHeight
    let scrollbarY = listContentStart + (ui.scrollOffset / maxScroll) * maxScrollbarY
    
    # Draw scrollbar track (subtle background)
    win.vg.beginPath()
    win.vg.roundedRect(scrollbarX - 1.0 * s, listContentStart, scrollbarWidth + 2.0 * s, listContentHeight, scrollbarWidth / 2)
    win.vg.fillColor(Color(r: ui.theme.separator.r, g: ui.theme.separator.g, b: ui.theme.separator.b, a: 0.3))
    win.vg.fill()
    
    # Draw scrollbar thumb
    win.vg.beginPath()
    win.vg.roundedRect(scrollbarX, scrollbarY, scrollbarWidth, scrollbarHeight, scrollbarWidth / 2)
    win.vg.fillColor(Color(r: ui.theme.textMuted.r, g: ui.theme.textMuted.g, b: ui.theme.textMuted.b, a: 0.6))
    win.vg.fill()


proc drawStyledButton*(win: GNVGWindow, x, y, w, h: float32, text: string, hovered: bool,
                       theme: ThemeColors, scale: float32, cornerRadius: float32 = 6.0,
                       customBgColor: Color = Color(r: 0, g: 0, b: 0, a: 0)) =
  ## Draw a macOS-style styled button with gradient and proper states
  ## If customBgColor is provided (a > 0), use it instead of theme.accent
  let bgColor = if customBgColor.a > 0:
      customBgColor
    elif hovered:
      theme.accentHover
    else:
      theme.accent
  let textColor = theme.buttonText
  
  let r = cornerRadius * scale
  
  # Draw button shadow for depth (slightly larger, softer)
  win.vg.beginPath()
  win.vg.roundedRect(x, y + 2.0 * scale, w, h, r)
  win.vg.fillColor(Color(r: 0, g: 0, b: 0, a: 0.08))
  win.vg.fill()
  
  # Draw button background with gradient
  win.vg.beginPath()
  win.vg.roundedRect(x, y, w, h, r)
  let bgPaint = win.vg.linearGradient(x, y, x, y + h, 
    Color(r: bgColor.r, g: bgColor.g, b: bgColor.b, a: 1.0),
    Color(r: bgColor.r * 0.9, g: bgColor.g * 0.9, b: bgColor.b * 0.9, a: 1.0))
  win.vg.fillPaint(bgPaint)
  win.vg.fill()
  
  # Draw top highlight line for 3D effect (full width, same corner radius)
  win.vg.beginPath()
  win.vg.roundedRect(x, y, w, h * 0.55, r)
  win.vg.fillColor(Color(r: 1.0, g: 1.0, b: 1.0, a: 0.1))
  win.vg.fill()
  
  # Draw subtle border (inset by 0.5px for crisp edges)
  win.vg.beginPath()
  win.vg.roundedRect(x + 0.5, y + 0.5, w - 1.0, h - 1.0, r - 0.5)
  win.vg.strokeColor(Color(r: 0, g: 0, b: 0, a: 0.1))
  win.vg.strokeWidth(1.0)
  win.vg.stroke()

  # Draw button text
  win.vg.fontSize(13 * scale)
  win.vg.fontFace("inter-regular")
  win.vg.fillColor(textColor)
  win.vg.textAlign(haCenter, vaMiddle)
  discard win.vg.text(x + w / 2, y + h / 2 + 1.0 * scale, text)

proc drawInfoDialog(ui: UI) =
  ## Draw the info dialog showing project description
  if ui.infoDialog.state == idsHidden:
    return
  
  let win = ui.window
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32
  let s = ui.scale
  
  # Update animation
  if ui.infoDialog.state == idsVisible:
    ui.infoDialog.anim = min(1.0, ui.infoDialog.anim + 0.1)
  else:  # idsClosing
    ui.infoDialog.anim = max(0.0, ui.infoDialog.anim - 0.1)
    if ui.infoDialog.anim <= 0.0:
      ui.infoDialog.state = idsHidden
      return
  
  let anim = ui.infoDialog.anim
  
  # Dialog dimensions - larger dialog for tree view
  let dialogW = min(500.0 * s, w - 60.0 * s)
  let dialogH = 280.0 * s
  let dialogX = (w - dialogW) / 2
  let dialogY = (h - dialogH) / 2
  
  # Background overlay - semi-transparent dark
  let overlayAlpha = 0.4 * anim
  let overlayColor = glfw_nanovg.Color(r: 0.1, g: 0.1, b: 0.1, a: overlayAlpha)
  win.vg.fillColor(overlayColor)
  win.vg.beginPath()
  win.vg.rect(0, 0, w, h)
  win.vg.fill()
  
  # Dialog background
  let bgAlpha = anim
  let dialogBg = glfw_nanovg.Color(
    r: ui.theme.dialogBackground.r,
    g: ui.theme.dialogBackground.g,
    b: ui.theme.dialogBackground.b,
    a: bgAlpha
  )
  win.vg.fillColor(dialogBg)
  win.vg.beginPath()
  win.vg.roundedRect(dialogX, dialogY, dialogW, dialogH, 12.0 * s)
  win.vg.fill()
  
  # Dialog border
  let borderColor = glfw_nanovg.Color(
    r: ui.theme.separator.r,
    g: ui.theme.separator.g,
    b: ui.theme.separator.b,
    a: bgAlpha
  )
  win.vg.strokeColor(borderColor)
  win.vg.strokeWidth(1.0 * s)
  win.vg.beginPath()
  win.vg.roundedRect(dialogX, dialogY, dialogW, dialogH, 12.0 * s)
  win.vg.stroke()
  
  # Gift ribbon style title banner (same as confirm dialog)
  let bannerHeight = 32.0 * s
  let bannerY = dialogY + 16.0 * s
  let notchSize = 12.0 * s
  let ribbonColor = ui.theme.accent
  
  # Draw ribbon background with swallowtail notch on right side only
  win.vg.beginPath()
  win.vg.moveTo(dialogX, bannerY)
  win.vg.lineTo(dialogX + dialogW - 40.0 * s - notchSize, bannerY)
  win.vg.lineTo(dialogX + dialogW - 40.0 * s, bannerY + bannerHeight * 0.5)
  win.vg.lineTo(dialogX + dialogW - 40.0 * s - notchSize, bannerY + bannerHeight)
  win.vg.lineTo(dialogX, bannerY + bannerHeight)
  win.vg.closePath()
  
  # Fill ribbon with gradient
  let ribbonPaint = win.vg.linearGradient(dialogX, bannerY, dialogX, bannerY + bannerHeight,
    glfw_nanovg.Color(r: ribbonColor.r, g: ribbonColor.g, b: ribbonColor.b, a: bgAlpha),
    glfw_nanovg.Color(r: ribbonColor.r * 0.85, g: ribbonColor.g * 0.85, b: ribbonColor.b * 0.85, a: bgAlpha))
  win.vg.fillPaint(ribbonPaint)
  win.vg.fill()
  
  # Draw top highlight line on ribbon
  win.vg.beginPath()
  win.vg.moveTo(dialogX + 1.0 * s, bannerY + 1.0 * s)
  win.vg.lineTo(dialogX + dialogW - 40.0 * s - notchSize, bannerY + 1.0 * s)
  win.vg.strokeColor(glfw_nanovg.Color(r: 1.0, g: 1.0, b: 1.0, a: 0.4 * bgAlpha))
  win.vg.strokeWidth(1.0)
  win.vg.stroke()
  
  # Draw bottom shadow line on ribbon
  win.vg.beginPath()
  win.vg.moveTo(dialogX + 1.0 * s, bannerY + bannerHeight - 1.0 * s)
  win.vg.lineTo(dialogX + dialogW - 40.0 * s - notchSize, bannerY + bannerHeight - 1.0 * s)
  win.vg.strokeColor(glfw_nanovg.Color(r: 0, g: 0, b: 0, a: 0.15 * bgAlpha))
  win.vg.strokeWidth(1.0)
  win.vg.stroke()
  
  # Title on ribbon
  let title = "Details"
  let titleColor = glfw_nanovg.Color(
    r: ui.theme.buttonText.r,
    g: ui.theme.buttonText.g,
    b: ui.theme.buttonText.b,
    a: bgAlpha
  )
  win.vg.fontSize(14 * s)
  win.vg.fontFace("inter-bold")
  win.vg.fillColor(titleColor)
  win.vg.textAlign(haCenter, vaMiddle)
  discard win.vg.text(dialogX + (dialogW - 40.0 * s) / 2, bannerY + bannerHeight / 2 + 1.0 * s, title)
  
  # Project path (truncated if needed) - positioned below ribbon banner
  let pathColor = glfw_nanovg.Color(
    r: ui.theme.textSecondary.r,
    g: ui.theme.textSecondary.g,
    b: ui.theme.textSecondary.b,
    a: bgAlpha
  )
  let contentStartY = bannerY + bannerHeight + 16.0 * s
  var displayPath = ui.infoDialog.projectPath
  let maxPathWidth = dialogW - 40.0 * s
  let pathWidth = measureText(win.vg, displayPath, 11.0 * s, InterFontHandles[ifRegular])
  if pathWidth > maxPathWidth:
    # Truncate from the beginning
    let avgCharWidth = pathWidth / displayPath.len.float32
    let maxChars = (maxPathWidth / avgCharWidth).int - 3
    if maxChars > 10:
      displayPath = "..." & displayPath[^maxChars..^1]
  drawText(win.vg, dialogX + 20.0 * s, contentStartY, displayPath, 11.0 * s, pathColor, InterFontHandles[ifRegular])
  
  # Description
  let descColor = glfw_nanovg.Color(
    r: ui.theme.textPrimary.r,
    g: ui.theme.textPrimary.g,
    b: ui.theme.textPrimary.b,
    a: bgAlpha
  )
  let descY = contentStartY + 25.0 * s
  let maxDescWidth = dialogW - 40.0 * s
  
  # Word wrap description
  # Note: Tree structure uses ASCII chars |, +, -, ` instead of Unicode
  var desc = ui.infoDialog.description
  # desc = desc.filterIt(it.int <= 127).join("")
  var lineY = descY
  let maxLines = 8  # Limit number of lines to prevent overflow
  var lineCount = 0
  
  # Split by newlines first - each line is rendered as-is (no word wrapping for tree structure)
  let lines = desc.split("\n")
  
  for line in lines:
    if lineCount >= maxLines:
      break
    
    # For tree lines, preserve them as-is (don't word wrap)
    # Just truncate if too long
    var displayLine = line
    let lineWidth = measureText(win.vg, displayLine, 13.0 * s, InterFontHandles[ifRegular])
    if lineWidth > maxDescWidth:
      # Truncate with ellipsis
      while displayLine.len > 0 and measureText(win.vg, displayLine & "...", 13.0 * s, InterFontHandles[ifRegular]) > maxDescWidth:
        displayLine = displayLine[0..^2]
      displayLine.add("...")
    
    drawText(win.vg, dialogX + 20.0 * s, lineY, displayLine, 13.0 * s, descColor, InterFontHandles[ifRegular])
    lineY += 18.0 * s
    lineCount += 1
  
  # Close button
  let btnW = 80.0 * s
  let btnH = 28.0 * s
  let btnX = dialogX + (dialogW - btnW) / 2
  let btnY = dialogY + dialogH - btnH - 20.0 * s
  
  # Use styled button with hover effect (use secondary button style like Cancel)
  let closeBgColor = if ui.infoDialog.closeButtonHovered:
                       ui.theme.buttonSecondaryHover
                     else:
                       ui.theme.buttonSecondary
  win.drawStyledButton(btnX, btnY, btnW, btnH, "Close", ui.infoDialog.closeButtonHovered,
                       ui.theme, s, 6.0, closeBgColor)

proc drawConfirmDialog(ui: UI) =
  ## Draw the confirmation dialog for trash actions
  if ui.confirmDialog.state == cdsHidden:
    return
  
  let win = ui.window
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32
  let s = ui.scale
  
  # Update animation
  if ui.confirmDialog.state == cdsVisible:
    ui.confirmDialog.anim = min(1.0, ui.confirmDialog.anim + 0.15)
  else:  # cdsClosing
    ui.confirmDialog.anim = max(0.0, ui.confirmDialog.anim - 0.15)
    if ui.confirmDialog.anim <= 0.0:
      ui.confirmDialog.state = cdsHidden
      return
  
  let anim = ui.confirmDialog.anim
  
  # Dialog dimensions
  let dialogW = 360.0 * s
  let dialogH = 180.0 * s
  let dialogX = (w - dialogW) / 2
  let dialogY = (h - dialogH) / 2
  
  # Background overlay
  let overlayAlpha = 0.4 * anim
  let overlayColor = glfw_nanovg.Color(r: 0.1, g: 0.1, b: 0.1, a: overlayAlpha)
  win.vg.fillColor(overlayColor)
  win.vg.beginPath()
  win.vg.rect(0, 0, w, h)
  win.vg.fill()
  
  # Dialog background
  let bgAlpha = anim
  let dialogBg = glfw_nanovg.Color(
    r: ui.theme.dialogBackground.r,
    g: ui.theme.dialogBackground.g,
    b: ui.theme.dialogBackground.b,
    a: bgAlpha
  )
  win.vg.fillColor(dialogBg)
  win.vg.beginPath()
  win.vg.roundedRect(dialogX, dialogY, dialogW, dialogH, 12.0 * s)
  win.vg.fill()
  
  # Dialog border
  let borderColor = glfw_nanovg.Color(
    r: ui.theme.separator.r,
    g: ui.theme.separator.g,
    b: ui.theme.separator.b,
    a: bgAlpha
  )
  win.vg.strokeColor(borderColor)
  win.vg.strokeWidth(1.0 * s)
  win.vg.beginPath()
  win.vg.roundedRect(dialogX, dialogY, dialogW, dialogH, 12.0 * s)
  win.vg.stroke()
  
  # Gift ribbon style title banner
  let bannerHeight = 32.0 * s
  let bannerY = dialogY + 16.0 * s
  let notchSize = 12.0 * s  # Size of the swallowtail notch
  let ribbonColor = ui.theme.accent
  
  # Draw ribbon background with swallowtail notch on right side only
  # Left side touches dialog edge, right side has notch
  win.vg.beginPath()
  # Start from top-left (at dialog edge)
  win.vg.moveTo(dialogX, bannerY)
  # Top edge to notch start
  win.vg.lineTo(dialogX + dialogW - 40.0 * s - notchSize, bannerY)
  # Top notch (down and right to center point)
  win.vg.lineTo(dialogX + dialogW - 40.0 * s, bannerY + bannerHeight * 0.5)
  # Bottom notch (up and left from center point)
  win.vg.lineTo(dialogX + dialogW - 40.0 * s - notchSize, bannerY + bannerHeight)
  # Bottom edge to left (at dialog edge)
  win.vg.lineTo(dialogX, bannerY + bannerHeight)
  # Close path back to top-left
  win.vg.closePath()
  
  # Fill ribbon with gradient
  let ribbonPaint = win.vg.linearGradient(dialogX, bannerY, dialogX, bannerY + bannerHeight,
    glfw_nanovg.Color(r: ribbonColor.r, g: ribbonColor.g, b: ribbonColor.b, a: bgAlpha),
    glfw_nanovg.Color(r: ribbonColor.r * 0.85, g: ribbonColor.g * 0.85, b: ribbonColor.b * 0.85, a: bgAlpha))
  win.vg.fillPaint(ribbonPaint)
  win.vg.fill()
  
  # Draw top highlight line on ribbon (only on straight edge)
  win.vg.beginPath()
  win.vg.moveTo(dialogX + 1.0 * s, bannerY + 1.0 * s)
  win.vg.lineTo(dialogX + dialogW - 40.0 * s - notchSize, bannerY + 1.0 * s)
  win.vg.strokeColor(glfw_nanovg.Color(r: 1.0, g: 1.0, b: 1.0, a: 0.4 * bgAlpha))
  win.vg.strokeWidth(1.0)
  win.vg.stroke()
  
  # Draw bottom shadow line on ribbon (only on straight edge)
  win.vg.beginPath()
  win.vg.moveTo(dialogX + 1.0 * s, bannerY + bannerHeight - 1.0 * s)
  win.vg.lineTo(dialogX + dialogW - 40.0 * s - notchSize, bannerY + bannerHeight - 1.0 * s)
  win.vg.strokeColor(glfw_nanovg.Color(r: 0, g: 0, b: 0, a: 0.15 * bgAlpha))
  win.vg.strokeWidth(1.0)
  win.vg.stroke()
  
  # Title on ribbon
  let titleColor = glfw_nanovg.Color(
    r: ui.theme.buttonText.r,
    g: ui.theme.buttonText.g,
    b: ui.theme.buttonText.b,
    a: bgAlpha
  )
  win.vg.fontSize(14 * s)
  win.vg.fontFace("inter-bold")
  win.vg.fillColor(titleColor)
  win.vg.textAlign(haCenter, vaMiddle)
  discard win.vg.text(dialogX + (dialogW - 40.0 * s) / 2, bannerY + bannerHeight / 2 + 1.0 * s, ui.confirmDialog.title)
  
  # Message (item name) - positioned below the ribbon banner
  let msgColor = glfw_nanovg.Color(
    r: ui.theme.textSecondary.r,
    g: ui.theme.textSecondary.g,
    b: ui.theme.textSecondary.b,
    a: bgAlpha
  )
  let contentStartY = bannerY + bannerHeight + 20.0 * s
  var displayMsg = ui.confirmDialog.message
  let maxMsgWidth = dialogW - 40.0 * s
  let msgWidth = measureText(win.vg, displayMsg, 13.0 * s, InterFontHandles[ifRegular])
  if msgWidth > maxMsgWidth:
    let avgCharWidth = msgWidth / displayMsg.len.float32
    let maxChars = (maxMsgWidth / avgCharWidth).int - 3
    if maxChars > 10:
      displayMsg = displayMsg[0..maxChars] & "..."
  drawText(win.vg, dialogX + 20.0 * s, contentStartY, displayMsg, 13.0 * s, msgColor, InterFontHandles[ifRegular])
  
  # Size info
  let sizeText = "Size: " & fileSizeHumanReadable(ui.confirmDialog.itemSize)
  drawText(win.vg, dialogX + 20.0 * s, contentStartY + 20.0 * s, sizeText, 12.0 * s, msgColor, InterFontHandles[ifRegular])
  
  # Buttons
  let btnW = 100.0 * s
  let btnH = 28.0 * s
  let btnSpacing = 12.0 * s
  let totalBtnW = btnW * 2 + btnSpacing
  let btnStartX = dialogX + (dialogW - totalBtnW) / 2
  let btnY = dialogY + dialogH - btnH - 25.0 * s
  
  # Cancel button (left) - use custom background color
  let cancelBtnX = btnStartX
  let cancelBgColor = if ui.confirmDialog.cancelButtonHovered:
                        ui.theme.buttonSecondaryHover
                      else:
                        ui.theme.buttonSecondary
  win.drawStyledButton(cancelBtnX, btnY, btnW, btnH, "Cancel", 
                       ui.confirmDialog.cancelButtonHovered, ui.theme, s, 6.0, cancelBgColor)
  
  # Confirm button (right) - destructive action
  let confirmBtnX = btnStartX + btnW + btnSpacing
  let confirmBgColor = if ui.confirmDialog.confirmButtonHovered:
                         ui.theme.buttonDestructiveHover
                       else:
                         ui.theme.buttonDestructive
  win.drawStyledButton(confirmBtnX, btnY, btnW, btnH, "Move to Trash",
                       ui.confirmDialog.confirmButtonHovered, ui.theme, s, 6.0, confirmBgColor)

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
  win.vg.fillColor(bgColor)
  win.vg.beginPath()
  win.vg.rect(0.0f, 0.0f, w, h)
  win.vg.fill()

  # Draw UI components
  when not defined(macosx):
    ui.drawDiskInfo()
    ui.drawMainButton()
  ui.drawAppList()
  
  # Draw info dialog on top
  ui.drawInfoDialog()
  
  # Draw confirmation dialog on top of everything
  ui.drawConfirmDialog()
  
  # ui.drawAboutDialog()

  # End NanoVG frame
  win.endFrame()

  # Swap buffers
  win.swapBuffers()

proc updateButtonState(ui: UI) =
  ## Update button hover/pressed state and handle clicks
  let s = ui.scale
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32
  let margin = 20.0 * s
  
  let btnW = 120.0 * s
  let btnH = 36.0 * s
  let btnX = w / 2 - btnW / 2
  let btnY = 70.0 * s

  let mx = ui.window.mouseXScaled
  let my = ui.window.mouseYScaled

  # Check if mouse is over main button
  
  # Check Info dialog first
  if ui.infoDialog.state == idsVisible:
    let dialogW = min(500.0 * s, w - 60.0 * s)
    let dialogH = 280.0 * s
    let dialogX = (w - dialogW) / 2
    let dialogY = (h - dialogH) / 2
    let btnW = 80.0 * s
    let btnH = 28.0 * s
    let btnX = dialogX + (dialogW - btnW) / 2
    let btnY = dialogY + dialogH - btnH - 20.0 * s
    
    # Check if mouse is over close button
    let overCloseBtn = mx >= btnX and mx <= btnX + btnW and my >= btnY and my <= btnY + btnH
    ui.infoDialog.closeButtonHovered = overCloseBtn
    
    if overCloseBtn:
      if not ui.lastCursorWasHand:
        ui.window.setCursor(csHand)
        ui.lastCursorWasHand = true
      if ui.window.mouseReleased:
        ui.infoDialog.state = idsClosing
        return
    else:
      # Check overlay click (outside dialog)
      let overDialog = mx >= dialogX and mx <= dialogX + dialogW and my >= dialogY and my <= dialogY + dialogH
      if not overDialog and ui.window.mouseReleased:
        ui.infoDialog.state = idsClosing
        return
      # Reset cursor if not over close button
      if ui.lastCursorWasHand:
        ui.window.setCursor(csArrow)
        ui.lastCursorWasHand = false
    
    # Don't process other clicks when dialog is open
    ui.buttonState = bsNormal
    return
  
  # Check confirmation dialog
  if ui.confirmDialog.state == cdsVisible:
    let dialogW = 360.0 * s
    let dialogH = 180.0 * s
    let dialogX = (w - dialogW) / 2
    let dialogY = (h - dialogH) / 2
    let btnW = 100.0 * s
    let btnH = 28.0 * s
    let btnSpacing = 12.0 * s
    let totalBtnW = btnW * 2 + btnSpacing
    let btnStartX = dialogX + (dialogW - totalBtnW) / 2
    let btnY = dialogY + dialogH - btnH - 25.0 * s
    let cancelBtnX = btnStartX
    let confirmBtnX = btnStartX + btnW + btnSpacing
    
    # Check cancel button hover
    let overCancel = mx >= cancelBtnX and mx <= cancelBtnX + btnW and my >= btnY and my <= btnY + btnH
    ui.confirmDialog.cancelButtonHovered = overCancel
    
    # Check confirm button hover
    let overConfirm = mx >= confirmBtnX and mx <= confirmBtnX + btnW and my >= btnY and my <= btnY + btnH
    ui.confirmDialog.confirmButtonHovered = overConfirm
    
    if overCancel or overConfirm:
      if not ui.lastCursorWasHand:
        ui.window.setCursor(csHand)
        ui.lastCursorWasHand = true
      if ui.window.mouseReleased:
        if overCancel:
          ui.confirmDialog.state = cdsClosing
        else:
          # Perform the trash action
          let i = ui.confirmDialog.appIndex
          let j = ui.confirmDialog.pathIndex
          let dirToClean = ui.confirmDialog.itemPath
          when defined(macosx):
            playTrashSound()
          
          if i == -1:
            # Clean all apps (toolbar clean all)
            ui.cleanAll()
          elif j == -1:
            # Full app clean - use startCleanAsync
            if ui.apps[i].task != nil:
              ui.apps[i].task.startCleanAsync()
          else:
            # Single item clean
            if moveToTrash(dirToClean):
              # Remove from cache
              ui.apps[i].task.cache.delete(j)
              # Update cached display data
              ui.apps[i].cachedDisplayPaths.delete(j)
              ui.apps[i].cachedSizeTexts.delete(j)
              ui.apps[i].cachedLastAccessed.delete(j)
              ui.apps[i].cachedProjectDir.delete(j)
              ui.apps[i].cacheVersion = ui.apps[i].task.cache.len
              # Update status
              var newTotal: int64 = 0
              for entry in ui.apps[i].task.cache:
                newTotal += entry.size
              if newTotal == 0:
                ui.apps[i].status = "Nothing found"
              else:
                ui.apps[i].status = fileSizeHumanReadable(newTotal)
              # Update disk info
              ui.diskInfo = getDiskSpaceInfo()
          ui.confirmDialog.state = cdsClosing
        return
    else:
      # Check overlay click (outside dialog)
      let overDialog = mx >= dialogX and mx <= dialogX + dialogW and my >= dialogY and my <= dialogY + dialogH
      if not overDialog and ui.window.mouseReleased:
        ui.confirmDialog.state = cdsClosing
        return
      # Reset cursor
      if ui.lastCursorWasHand:
        ui.window.setCursor(csArrow)
        ui.lastCursorWasHand = false
    
    # Don't process other clicks when dialog is open
    ui.buttonState = bsNormal
    return
  
  # Check About dialog
  if ui.aboutDialog == adsVisible:
    # if ui.window.mouseReleased:
    #   if ui.handleAboutDialogClick(mx, my):
    #     return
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
  let headerHeight = 24.0 * s
  let listContentStart = startY + headerHeight + 8.0 * s
  let listContentHeight = h - startY - margin - headerHeight - 16.0 * s

  # Check if mouse is in list content area
  let inListArea = mx >= margin and mx <= w - margin and my >= listContentStart and my <= listContentStart + listContentHeight

  var currentY = listContentStart - ui.scrollOffset
  for i, app in ui.apps:
    if app.fadeOutAnim >= 1.0:
      continue
    
    let fadeScale = if app.fadeOutAnim < -900.0 or app.fadeOutAnim < 0.0:
      1.0
    else:
      let t = 1.0 - app.fadeOutAnim
      t * t
    
    # Calculate full expanded height for consistent scroll tracking
    var fullExpandedHeight = 0.0
    if app.expanded and app.task != nil and app.task.cache.len > 0:
      let expandedItemHeight = 22.0 * s
      fullExpandedHeight = app.task.cache.len.float32 * expandedItemHeight + 8.0 * s
    
    let currentItemHeight = itemHeight * fadeScale
    if currentItemHeight < 1.0:
      currentY += currentItemHeight + fullExpandedHeight
      continue

    # Skip if item is outside visible area (for hit testing - use full height)
    let totalItemHeight = currentItemHeight + fullExpandedHeight
    if currentY + totalItemHeight < listContentStart or currentY > listContentStart + listContentHeight:
      currentY += currentItemHeight + fullExpandedHeight
      continue
    
    # Check if this app has cache (has icons)
    if app.task != nil and app.task.cache.len > 0 and inListArea:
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
          # Show confirmation dialog for cleaning entire app
          var totalSize: int64 = 0
          for entry in app.task.cache:
            totalSize += entry.size
          ui.confirmDialog.title = "Move to Trash"
          ui.confirmDialog.message = app.name & " (" & $app.task.cache.len & " items)"
          ui.confirmDialog.itemPath = ""  # Empty path indicates full app clean
          ui.confirmDialog.itemSize = totalSize
          ui.confirmDialog.appIndex = i
          ui.confirmDialog.pathIndex = -1  # -1 indicates full app clean
          ui.confirmDialog.state = cdsVisible
          ui.confirmDialog.anim = 0.0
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
    
    # Check for expanded row icons (info and trash for each path)
    # Use animated height for hit testing since we need to match what's visually displayed
    if app.expanded and app.task != nil and app.task.cache.len > 0:
      let expandedItemHeight = 22.0 * s
      let expandedY = currentY  # Start of expanded area (currentY is already at the end of main row)
      let animatedExpandedHeight = fullExpandedHeight * app.expandAnim
      
      for j in 0 ..< app.task.cache.len:
        let rowY = expandedY + 4.0 * s + j.float32 * expandedItemHeight
        let iconY = rowY + expandedItemHeight / 2 - 8.0 * s
        let trashX = w - margin - 60.0 * s
        let infoX = w - margin - 30.0 * s
        
        # Check trash icon for this row (16x16) - now first
        if mx >= trashX and mx <= trashX + 16.0 * s and my >= iconY and my <= iconY + 16.0 * s:
          overListItem = true
          ui.hoverTrashAppIndex = i
          ui.hoverTrashPathIndex = j
          if not ui.lastCursorWasHand:
            ui.window.setCursor(csHand)
            ui.lastCursorWasHand = true
          if ui.window.mouseReleased:
            # Show confirmation dialog
            let dirToClean = ui.apps[i].task.cache[j].name
            let sizeCleaned = ui.apps[i].task.cache[j].size
            ui.confirmDialog.title = "Move to Trash"
            ui.confirmDialog.message = extractFilename(dirToClean)
            ui.confirmDialog.itemPath = dirToClean
            ui.confirmDialog.itemSize = sizeCleaned
            ui.confirmDialog.appIndex = i
            ui.confirmDialog.pathIndex = j
            ui.confirmDialog.state = cdsVisible
            ui.confirmDialog.anim = 0.0
        
        # Check info icon (16x16) - now second
        elif mx >= infoX and mx <= infoX + 16.0 * s and my >= iconY and my <= iconY + 16.0 * s:
          overListItem = true
          ui.hoverInfoAppIndex = i
          ui.hoverInfoPathIndex = j
          if not ui.lastCursorWasHand:
            ui.window.setCursor(csHand)
            ui.lastCursorWasHand = true
          if ui.window.mouseReleased:
            # Show info dialog with project description
            let projectDir = parentDir(app.task.cache[j].name)
            let description = getProjectDescription(projectDir)
            ui.infoDialog.projectPath = app.task.cache[j].name
            ui.infoDialog.description = if description.len > 0: description else: generateFileTree(app.task.cache[j].name)
            ui.infoDialog.state = idsVisible
            ui.infoDialog.anim = 0.0
      
      currentY += fullExpandedHeight
    
    # Note: currentY has been updated with both main item height and (if applicable) expanded height
  
  # Reset hover indices if not over list items
  if not overListItem:
    ui.hoverTrashIndex = -1
    ui.hoverArrowIndex = -1
    ui.hoverInfoAppIndex = -1
    ui.hoverInfoPathIndex = -1
    ui.hoverTrashAppIndex = -1
    ui.hoverTrashPathIndex = -1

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

    # Handle scroll input (respects system scroll direction setting)
    let (_, scrollDeltaY) = ui.window.getAndClearScrollDelta(ui.scale)
    if scrollDeltaY != 0:
      # scrollDeltaY > 0 means scrolling down (content moves up)
      # scrollDeltaY < 0 means scrolling up (content moves down)
      # This follows the system scroll direction setting (including natural scrolling)
      ui.scrollOffset -= scrollDeltaY * 30.0  # Subtract to match scroll direction

    # Update button state
    ui.updateButtonState()

    # Clear input state for next frame
    ui.window.clearInputState()

    # Update animations
    ui.updateAnimations()
    # ui.updateAboutDialogAnimation()

    # Draw frame
    ui.draw()

    # Poll for task progress
    for app in ui.apps.mitems:
      if app.detected and app.task != nil:
        if app.task.isScanning or app.task.isCleaning:
          discard app.task.pollMessages()

proc scanAll*(ui: UI) =
  ## Start scanning all apps
  ui.appState = asScanning
  when defined(macosx):
    updateToolbarButton(tbsScanning)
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
