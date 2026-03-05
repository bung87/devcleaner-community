import std/[times, sets, os, strutils]
import ./[task, disk_info, macos_utils, constants, filesize, scanner, config_parser, types, utils, theme, native_toolbar, fonts, readme_summarizer, ui_constants, app_state_machine]
import chronicles
import pixie except Color
import nanovg
import ./glfw_nanovg
import ./rendering
import ./icons
import ./ui_widgets

type
  Window* = glfw_nanovg.GNVGWindow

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
  InfoDialog = object
    sm: DialogStateMachine
    btnHover: bool       # Is mouse hovering over button
    btnPressed: bool     # Is mouse button pressed
    projectPath: string
    description: string

  # Confirmation dialog for trash actions
  ConfirmDialog = object
    sm: DialogStateMachine
    btnHover: bool       # Is mouse hovering over any button
    btnPressed: bool     # Is mouse button pressed
    btnTarget: int       # 0=none, 1=confirm(primary), 2=cancel(secondary)
    title: string
    message: string
    itemPath: string
    itemSize: int64
    appIndex: int
    pathIndex: int
    onConfirm: proc()  # Callback when confirmed

  ButtonState* = enum
    bsNormal
    bsHover
    bsPressed

  UI* = ref object
    window*: Window
    appStateMachine*: AppStateMachine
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
    aboutDialog: DialogStateMachine
    infoDialog: InfoDialog  # Dialog for showing project description
    confirmDialog: ConfirmDialog  # Dialog for trash confirmation
    appVersion: string
    fbWidth: int32       # Framebuffer width (actual pixels for Retina)
    fbHeight: int32      # Framebuffer height (actual pixels for Retina)
    scale: float32
    iconSize: int32
    diskIcon: nanovg.Image  # Disk icon image
    lastCursorWasHand: bool  # Track last cursor state to avoid redundant cursor calls

# Helper template to access current app state
template appState(ui: UI): AppState = ui.appStateMachine.getState

# Helper template to check if any dialog is open
template isAnyDialogOpen(ui: UI): bool = 
  not ui.infoDialog.sm.isDialogHidden or not ui.confirmDialog.sm.isDialogHidden

# Forward declarations
proc draw*(ui: UI)
proc updateAnimations(ui: UI)
proc initTasks(ui: UI)
proc scanAll*(ui: UI)
proc cleanAll*(ui: UI)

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
          for j, idx in needFadeOut:
            ui.apps[idx].fadeOutAnim = -FadeAnimationDuration * j.float32

          ui.diskInfo = getDiskSpaceInfo()

          # Remove from pending scans and update button if all done
          ui.pendingScans.excl(state.name)
          if ui.pendingScans.len == 0 and ui.appState == asScanning:
            ui.appStateMachine.sendEvent(aseScanComplete)
        of ttClean:
          for i, app in ui.apps:
            if app.name == state.name:
              ui.apps[i].status = "cleaned"
              # Clear the cache so trash icon disappears
              if ui.apps[i].task != nil:
                ui.apps[i].task.cache.setLen(0)
              break
          ui.diskInfo = getDiskSpaceInfo()

    ui.apps.add(AppEntry(name: config.name, status: "", detected: true, task: task, expanded: false, expandAnim: 0.0, fadeOutAnim: FadeInactiveValue))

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
    gUIInstance.confirmDialog.sm.sendDialogEvent(deShow)
    gUIInstance.window.mouseReleased = false  # Consume event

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
    appVersion: Version,
    lastCursorWasHand: false
  )

  # Initialize app state machine
  result.appStateMachine.initAppStateMachine()

  # Initialize dialog state machines
  result.aboutDialog.initDialogStateMachine()
  result.infoDialog.sm.initDialogStateMachine()
  result.confirmDialog.sm.initDialogStateMachine()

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

template theme(ui: UI): ThemeColors = getCurrentTheme()

proc updateAnimations(ui: UI) =
  ## Update all animations (fade-out and expand/collapse)
  const frameTime = 1.0 / 60.0
  var i = 0
  while i < ui.apps.len:
    # Update fade-out animation
    let fadeAnim = ui.apps[i].fadeOutAnim
    if fadeAnim < InactiveFadeThreshold:
      discard
    elif fadeAnim < 0.0:
      ui.apps[i].fadeOutAnim += frameTime
      if ui.apps[i].fadeOutAnim >= 0.0:
        ui.apps[i].fadeOutAnim = 0.0
    elif fadeAnim >= 0.0 and fadeAnim < 1.0:
      ui.apps[i].fadeOutAnim += FadeAnimationStep
      if ui.apps[i].fadeOutAnim >= 1.0:
        ui.apps.delete(i)
        continue

    # Update expand/collapse animation
    let targetExpand = if ui.apps[i].expanded: 1.0 else: 0.0
    if ui.apps[i].expandAnim < targetExpand:
      ui.apps[i].expandAnim += ExpandAnimationSpeed
      if ui.apps[i].expandAnim > targetExpand:
        ui.apps[i].expandAnim = targetExpand
    elif ui.apps[i].expandAnim > targetExpand:
      ui.apps[i].expandAnim -= ExpandAnimationSpeed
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
    let startY = WindowPaddingMacOS * s
  else:
    let startY = WindowPaddingOther * s
  let itemHeight = ListItemHeight * s
  let margin = WindowMargin * s
  let containerWidth = w - margin * 2
  let containerHeight = h - startY - margin

  # Draw list background
  drawRoundedRect(win.vg, margin, startY, containerWidth, containerHeight, ListCornerRadius * s, ui.theme.listBackground)

  # Draw list header
  let headerHeight = ListHeaderHeight * s
  let headerY = startY + headerHeight / 2 + ListHeaderTextOffset * s

  # Draw header text
  drawText(win.vg, margin + AppColumnX * s, headerY, "App", HeaderFontSize * s, ui.theme.subtitle, getFontForText("App", preferBold=true))
  drawText(win.vg, margin + StatusColumnX * s, headerY, "Status", HeaderFontSize * s, ui.theme.subtitle, getFontForText("Status", preferBold=true))
  let durationHeaderWidth = measureText(win.vg, "Duration", HeaderFontSize * s, getFontForText("Duration", preferBold=true))
  let durationHeaderX = w - margin - DurationColumnRightOffset * s - durationHeaderWidth
  drawText(win.vg, durationHeaderX, headerY, "Duration", HeaderFontSize * s, ui.theme.subtitle, getFontForText("Duration", preferBold=true))

  # Draw underline
  drawLine(win.vg, margin + ListSeparatorPadding * s, startY + headerHeight + ListContentPadding * s,
           w - margin - ListSeparatorPadding * s, startY + headerHeight + ListContentPadding * s, s, ui.theme.separator)

  # Calculate total content height for scrolling
  var totalContentHeight = 0.0
  for app in ui.apps:
    if app.fadeOutAnim >= 1.0:
      continue
    let fadeScale = if app.fadeOutAnim < InactiveFadeThreshold or app.fadeOutAnim < 0.0:
      1.0
    else:
      let t = 1.0 - app.fadeOutAnim
      t * t
    let currentItemHeight = itemHeight * fadeScale
    if currentItemHeight >= 1.0:
      totalContentHeight += currentItemHeight
      if app.expanded and app.task != nil and app.task.cache.len > 0:
        let expandedItemHeight = ExpandedItemHeight * s
        totalContentHeight += app.task.cache.len.float32 * expandedItemHeight + ListContentPadding * s

  # Calculate visible content area (below header)
  let listContentStart = startY + headerHeight + ListContentPadding * s
  let listContentHeight = containerHeight - headerHeight - ListContentBottomPadding * s

  # Clamp scroll offset
  let maxScroll = max(0.0, totalContentHeight - listContentHeight)
  ui.scrollOffset = clamp(ui.scrollOffset, 0.0, maxScroll)

  # Set up scissor for list content area (clip items outside visible area)
  win.vg.save()
  win.vg.scissor(margin, listContentStart, containerWidth, listContentHeight)

  # Draw list items with scroll offset
  var currentY = listContentStart - ui.scrollOffset

  # Pre-compute font for Latin-only text (duration strings like "1.5s")
  let latinFont = getLatinFont(preferBold=false)

  for i, app in ui.apps:
    # Skip rendering if fully faded out
    if app.fadeOutAnim >= 1.0:
      continue

    let fadeScale = if app.fadeOutAnim < InactiveFadeThreshold or app.fadeOutAnim < 0.0:
      1.0
    else:
      let t = 1.0 - app.fadeOutAnim
      t * t

    let currentItemHeight = itemHeight * fadeScale
    if currentItemHeight < 1.0:
      continue

    var fullExpandedHeight = 0.0
    var expandedHeight = 0.0
    if app.expanded and app.task != nil and app.task.cache.len > 0:
      let expandedItemHeight = ExpandedItemHeight * s
      fullExpandedHeight = app.task.cache.len.float32 * expandedItemHeight + ListContentPadding * s
      expandedHeight = fullExpandedHeight * app.expandAnim
    
    # Skip if item is completely outside visible area (using full height for culling)
    # This ensures we don't skip items where only the expanded content is visible
    let totalItemHeight = currentItemHeight + fullExpandedHeight
    if currentY + totalItemHeight < listContentStart or currentY > listContentStart + listContentHeight:
      currentY += currentItemHeight + fullExpandedHeight
      continue

    if i mod 2 == 0:
      drawRect(win.vg, margin, currentY, containerWidth, currentItemHeight, ui.theme.rowBackgroundAlt)

    drawText(win.vg, margin + AppColumnX * s, currentY + currentItemHeight / 2, app.name, AppNameFontSize * s, ui.theme.textPrimary, getFontForText(app.name, preferBold=false))

    let statusX = margin + StatusColumnX * s
    let statusY = currentY + currentItemHeight / 2

    if app.task != nil and app.task.isScanning:
      drawText(win.vg, statusX, statusY, "scanning...", StatusFontSize * s, ui.theme.textPrimary, getFontForText("scanning...", preferBold=false))
      let spinnerX = statusX + 70.0 * s
      let spinnerY = statusY - 6.0 * s
      let progress = (epochTime() mod 1.0).float32
      drawSpinner(win.vg, spinnerX, spinnerY, SpinnerSize * s, progress, ui.theme.accent)
    elif app.status == "Nothing found":
      drawText(win.vg, statusX, statusY, app.status, StatusFontSize * s, ui.theme.textPrimary, getFontForText(app.status, preferBold=false))
      if app.duration > 0:
        let durationStr = formatFloat(app.duration, ffDecimal, 1) & "s"
        let durationWidth = measureText(win.vg, durationStr, StatusFontSize * s, latinFont)
        let durationX = w - margin - DurationColumnRightOffset * s - durationWidth
        drawText(win.vg, durationX, statusY, durationStr, StatusFontSize * s, ui.theme.textMuted, latinFont)
    elif app.status.len > 0 and app.task != nil and app.task.cache.len > 0:
      var totalSize: int64 = 0
      for entry in app.task.cache:
        totalSize += entry.size
      let sizeText = fileSizeHumanReadable(totalSize)
      drawText(win.vg, statusX, statusY, sizeText, StatusFontSize * s, ui.theme.textPrimary, getFontForText(sizeText, preferBold=false))
      if app.duration > 0:
        let durationStr = formatFloat(app.duration, ffDecimal, 1) & "s"
        let durationWidth = measureText(win.vg, durationStr, StatusFontSize * s, latinFont)
        let durationX = w - margin - DurationColumnRightOffset * s - durationWidth
        drawText(win.vg, durationX, statusY, durationStr, StatusFontSize * s, ui.theme.textMuted, latinFont)

      let iconY = currentY + currentItemHeight / 2 - IconYOffset * s
      let trashX = w - margin - 60.0 * s
      let chevronX = w - margin - 30.0 * s

      let trashColor = if ui.hoverTrashIndex == i: ui.theme.accent else: ui.theme.textMuted
      let chevronColor = if ui.hoverArrowIndex == i: ui.theme.accent else: ui.theme.textMuted

      if app.task != nil and app.task.cache.len > 0:
        drawTrashIcon(win.vg, trashX, iconY, TrashIconSize * s, trashColor)

      let chevronAngle = app.expandAnim * 90.0
      win.vg.save()
      win.vg.translate(chevronX + IconYOffset * s, iconY + IconYOffset * s)
      win.vg.rotate(chevronAngle * 3.14159 / 180.0)
      drawChevronRight(win.vg, -IconYOffset * s, -IconYOffset * s, ChevronIconSize * s, chevronColor)
      win.vg.restore()
      
      if app.expandAnim > 0.0 and app.task.cache.len > 0:
        let expandedY = currentY + currentItemHeight
        let expandedItemHeight = ExpandedItemHeight * s
        let detailFontSize = DetailFontSize * s
        let pathStartX = margin + ExpandedPathIndent * s
        let sizePadding = ExpandedSizePadding * s

        let totalExpandedHeight = (app.task.cache.len.float32 * expandedItemHeight + ListContentPadding * s) * app.expandAnim
        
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
            
            let pathWidth = measureText(win.vg, displayPath, detailFontSize, getFontForText(displayPath, preferBold=false))
            if pathWidth > ui.apps[i].cachedMaxPathWidth:
              ui.apps[i].cachedMaxPathWidth = pathWidth
        
        let sizeColumnX = pathStartX + ui.apps[i].cachedMaxPathWidth + sizePadding
        let lastAccessedColumnX = sizeColumnX + ExpandedSizeColumnWidth * s

        let sepColor = ui.theme.separator.withAlpha(app.expandAnim)
        drawLine(win.vg, margin + ExpandedSeparatorPadding * s, expandedY, w - margin - ExpandedSeparatorPadding * s, expandedY, s, sepColor)
        
        # Clip the expanded content area for smooth animation
        # Ensure scissor doesn't overflow above listContentStart
        let scissorY = max(expandedY, listContentStart)
        let scissorHeight = max(0.0, totalExpandedHeight - (scissorY - expandedY))
        win.vg.save()
        win.vg.scissor(margin, scissorY, containerWidth, scissorHeight)
        
        var detailY = expandedY + ExpandedItemPadding * s
        for j in 0 ..< ui.apps[i].cachedDisplayPaths.len:
          let rowProgress = min(1.0, max(0.0, (app.expandAnim * app.task.cache.len.float32 - j.float32)))
          if rowProgress <= 0.0:
            break

          let textColor = ui.theme.textSecondary.withAlpha(rowProgress)
          let mutedColor = ui.theme.textMuted.withAlpha(rowProgress)

          drawText(win.vg, pathStartX, detailY + expandedItemHeight / 2, ui.apps[i].cachedDisplayPaths[j], detailFontSize, textColor, getFontForText(ui.apps[i].cachedDisplayPaths[j], preferBold=false))
          drawText(win.vg, sizeColumnX, detailY + expandedItemHeight / 2, ui.apps[i].cachedSizeTexts[j], detailFontSize, mutedColor, latinFont)
          drawText(win.vg, lastAccessedColumnX, detailY + expandedItemHeight / 2, ui.apps[i].cachedLastAccessed[j], detailFontSize, mutedColor, latinFont)

          let iconY = detailY + expandedItemHeight / 2 - DetailIconYOffset * s
          let trashX = w - margin - 60.0 * s
          let infoX = w - margin - 30.0 * s
          
          # Trash icon color (hover highlight)
          let trashColor = if ui.hoverTrashAppIndex == i and ui.hoverTrashPathIndex == j:
                             ui.theme.accent
                           else:
                             ui.theme.textMuted
          let trashColorWithAlpha = trashColor.withAlpha(rowProgress)

          # Info icon color (hover highlight)
          let infoColor = if ui.hoverInfoAppIndex == i and ui.hoverInfoPathIndex == j:
                            ui.theme.accent
                          else:
                            ui.theme.textMuted
          let infoColorWithAlpha = infoColor.withAlpha(rowProgress)
          
          drawTrashIcon(win.vg, trashX, iconY, DetailTrashIconSize * s, trashColorWithAlpha)
          drawInfoIcon(win.vg, infoX, iconY, DetailInfoIconSize * s, infoColorWithAlpha)
          
          detailY += expandedItemHeight
        
        win.vg.restore()
    elif app.status.len > 0:
      drawText(win.vg, statusX, statusY + 3.0 * s, app.status, 12.0 * s, ui.theme.textMuted, getFontForText(app.status, preferBold=false))

    if i < ui.apps.len - 1 and app.fadeOutAnim < 1.0:
      let separatorY = currentY + currentItemHeight - s
      drawLine(win.vg, margin + ListSeparatorPadding * s, separatorY, w - margin - ListSeparatorPadding * s, separatorY, ListSeparatorLineWidth * s, ui.theme.separator)

    currentY += currentItemHeight + fullExpandedHeight

  # Restore scissor
  win.vg.restore()

  if totalContentHeight > listContentHeight:
    let scrollbarWidth = ScrollbarWidth * s
    let scrollbarX = w - margin - scrollbarWidth
    let scrollbarHeight = listContentHeight * (listContentHeight / totalContentHeight)
    let maxScrollbarY = listContentHeight - scrollbarHeight
    let scrollbarY = listContentStart + (ui.scrollOffset / maxScroll) * maxScrollbarY

    drawRoundedRect(win.vg, scrollbarX - s, listContentStart, scrollbarWidth + 2.0 * s, listContentHeight, scrollbarWidth / 2,
                    ui.theme.separator.withAlpha(ScrollbarTrackAlpha))

    drawRoundedRect(win.vg, scrollbarX, scrollbarY, scrollbarWidth, scrollbarHeight, scrollbarWidth / 2,
                    ui.theme.textMuted.withAlpha(ScrollbarThumbAlpha))

proc drawInfoDialog(ui: UI) =
  let win = ui.window
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32
  let s = ui.scale

  # Update state machine and get animation/draw info
  let (shouldDraw, anim) = ui.infoDialog.sm.update(InfoDialogAnimSpeed)
  if not shouldDraw:
    return

  let dialogW = min(InfoDialogWidth * s, w - InfoDialogMinMargin * s)
  let dialogH = InfoDialogHeight * s
  let dialogX = (w - dialogW) / 2
  let dialogY = (h - dialogH) / 2
  let bgAlpha = anim

  let btnW = InfoDialogButtonWidth * s
  let btnH = InfoDialogButtonHeight * s
  let btnX = dialogX + (dialogW - btnW) / 2
  let btnY = dialogY + dialogH - btnH - InfoDialogButtonYOffset * s

  # Draw dialog frame (overlay, background, border, ribbon banner)
  drawDialogFrame(win.vg, w, h, dialogX, dialogY, dialogW, dialogH, s, bgAlpha, ui.theme)

  # Draw dialog title
  let bannerHeight = InfoDialogBannerHeight * s
  let bannerY = dialogY + InfoDialogBannerYOffset * s
  drawDialogTitle(win.vg, dialogX, bannerY, dialogW, bannerHeight, s, bgAlpha, ui.theme, "Details", getFontForText("Details", preferBold=true))

  let contentStartY = bannerY + bannerHeight + 16.0 * s
  var displayPath = ui.infoDialog.projectPath
  let maxPathWidth = dialogW - InfoDialogContentPadding * 2 * s
  let pathFont = getFontForText(displayPath, preferBold=false)
  let pathWidth = measureText(win.vg, displayPath, InfoDialogPathFontSize * s, pathFont)
  if pathWidth > maxPathWidth:
    let avgCharWidth = pathWidth / displayPath.len.float32
    let maxChars = (maxPathWidth / avgCharWidth).int - 3
    if maxChars > 10:
      displayPath = "..." & displayPath[^maxChars..^1]
  drawText(win.vg, dialogX + InfoDialogContentPadding * s, contentStartY, displayPath, InfoDialogPathFontSize * s, ui.theme.textSecondary.withAlpha(bgAlpha), pathFont)
  let descY = contentStartY + 25.0 * s
  let maxDescWidth = dialogW - InfoDialogContentPadding * 2 * s

  var desc = ui.infoDialog.description
  var lineY = descY
  let maxLines = InfoDialogMaxLines
  var lineCount = 0
  
  # Split by newlines first - each line is rendered as-is (no word wrapping for tree structure)
  let lines = desc.split("\n")
  
  for line in lines:
    if lineCount >= maxLines:
      break
    
    var displayLine = line
    let lineFont = getFontForText(displayLine, preferBold=false)
    let lineWidth = measureText(win.vg, displayLine, InfoDialogDescFontSize * s, lineFont)
    if lineWidth > maxDescWidth:
      while displayLine.len > 0 and measureText(win.vg, displayLine & "...", InfoDialogDescFontSize * s, lineFont) > maxDescWidth:
        displayLine = displayLine[0..^2]
      displayLine.add("...")

    drawText(win.vg, dialogX + InfoDialogContentPadding * s, lineY, displayLine, InfoDialogDescFontSize * s, ui.theme.textPrimary.withAlpha(bgAlpha), lineFont)
    lineY += InfoDialogLineHeight * s
    lineCount += 1
  
  let closeBgColor = if ui.infoDialog.btnHover:
                       ui.theme.buttonSecondaryHover
                     else:
                       ui.theme.buttonSecondary
  drawStyledButton(win.vg, btnX, btnY, btnW, btnH, "Close", ui.infoDialog.btnHover,
                       ui.theme, s, 6.0, closeBgColor)

proc drawConfirmDialog(ui: UI) =
  let win = ui.window
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32
  let s = ui.scale

  # Update state machine and get animation/draw info
  let (shouldDraw, anim) = ui.confirmDialog.sm.update(ConfirmDialogAnimSpeed)
  if not shouldDraw:
    return

  let dialogW = ConfirmDialogWidth * s
  let dialogH = ConfirmDialogHeight * s
  let dialogX = (w - dialogW) / 2
  let dialogY = (h - dialogH) / 2
  let bgAlpha = anim

  let btnW = ConfirmDialogButtonWidth * s
  let btnH = ConfirmDialogButtonHeight * s
  let btnSpacing = ConfirmDialogButtonSpacing * s
  let totalBtnW = btnW * 2 + btnSpacing
  let btnStartX = dialogX + (dialogW - totalBtnW) / 2
  let btnY = dialogY + dialogH - btnH - ConfirmDialogButtonYOffset * s
  let cancelBtnX = btnStartX
  let confirmBtnX = btnStartX + btnW + btnSpacing

  # Draw dialog frame (overlay, background, border, ribbon banner)
  drawDialogFrame(win.vg, w, h, dialogX, dialogY, dialogW, dialogH, s, bgAlpha, ui.theme)

  # Draw dialog title
  let bannerHeight = InfoDialogBannerHeight * s
  let bannerY = dialogY + InfoDialogBannerYOffset * s
  drawDialogTitle(win.vg, dialogX, bannerY, dialogW, bannerHeight, s, bgAlpha, ui.theme, ui.confirmDialog.title, getFontForText(ui.confirmDialog.title, preferBold=true))

  let contentStartY = bannerY + bannerHeight + ConfirmDialogContentPadding * s
  var displayMsg = ui.confirmDialog.message
  let maxMsgWidth = dialogW - ConfirmDialogContentPadding * 2 * s
  let msgFont = getFontForText(displayMsg, preferBold=false)
  let msgWidth = measureText(win.vg, displayMsg, ConfirmDialogMsgFontSize * s, msgFont)
  if msgWidth > maxMsgWidth:
    let avgCharWidth = msgWidth / displayMsg.len.float32
    let maxChars = (maxMsgWidth / avgCharWidth).int - 3
    if maxChars > 10:
      displayMsg = displayMsg[0..maxChars] & "..."
  drawText(win.vg, dialogX + ConfirmDialogContentPadding * s, contentStartY, displayMsg, ConfirmDialogMsgFontSize * s, ui.theme.textSecondary.withAlpha(bgAlpha), msgFont)

  let sizeText = "Size: " & fileSizeHumanReadable(ui.confirmDialog.itemSize)
  drawText(win.vg, dialogX + ConfirmDialogContentPadding * s, contentStartY + 20.0 * s, sizeText, ConfirmDialogSizeFontSize * s, ui.theme.textSecondary.withAlpha(bgAlpha), getFontForText(sizeText, preferBold=false))

  # Cancel button (left)
  let cancelHover = ui.confirmDialog.btnHover and ui.confirmDialog.btnTarget == 2
  let cancelBgColor = if cancelHover:
                        ui.theme.buttonSecondaryHover
                      else:
                        ui.theme.buttonSecondary
  drawStyledButton(win.vg, cancelBtnX, btnY, btnW, btnH, "Cancel",
                       cancelHover, ui.theme, s, 6.0, cancelBgColor)

  # Confirm button (right)
  let confirmHover = ui.confirmDialog.btnHover and ui.confirmDialog.btnTarget == 1
  let confirmBgColor = if confirmHover:
                         ui.theme.buttonDestructiveHover
                       else:
                        ui.theme.buttonDestructive
  drawStyledButton(win.vg, confirmBtnX, btnY, btnW, btnH, "Move to Trash",
                       confirmHover, ui.theme, s, 6.0, confirmBgColor)

proc draw*(ui: UI) =
  ## Main draw function called every frame
  let win = ui.window
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32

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
  let s = ui.scale
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32
  let margin = WindowMargin * s

  let btnW = MainButtonWidth * s
  let btnH = MainButtonHeight * s
  let btnX = w / 2 - btnW / 2
  let btnY = MainButtonYOffset * s

  let mx = ui.window.mouseXScaled
  let my = ui.window.mouseYScaled

  # Dialog input handling is done inside draw procedures
  # Just reset state when dialogs are open
  if ui.isAnyDialogOpen:
    ui.buttonState = bsNormal
    ui.hoverTrashIndex = -1
    ui.hoverArrowIndex = -1
    return

  let overButton = mx >= btnX and mx <= btnX + btnW and my >= btnY and my <= btnY + btnH

  var overListItem = false
  when defined(macosx):
    let startY = WindowPaddingMacOS * s
  else:
    let startY = WindowPaddingOther * s
  let itemHeight = ListItemHeight * s
  let headerHeight = ListHeaderHeight * s
  let listContentStart = startY + headerHeight + ListContentPadding * s
  let listContentHeight = h - startY - margin - headerHeight - ListContentBottomPadding * s

  # Check if mouse is in list content area
  let inListArea = mx >= margin and mx <= w - margin and my >= listContentStart and my <= listContentStart + listContentHeight

  var currentY = listContentStart - ui.scrollOffset
  for i, app in ui.apps:
    if app.fadeOutAnim >= 1.0:
      continue

    let fadeScale = if app.fadeOutAnim < InactiveFadeThreshold or app.fadeOutAnim < 0.0:
      1.0
    else:
      let t = 1.0 - app.fadeOutAnim
      t * t

    var fullExpandedHeight = 0.0
    if app.expanded and app.task != nil and app.task.cache.len > 0:
      let expandedItemHeight = ExpandedItemHeight * s
      fullExpandedHeight = app.task.cache.len.float32 * expandedItemHeight + ListContentPadding * s

    let currentItemHeight = itemHeight * fadeScale
    if currentItemHeight < 1.0:
      currentY += currentItemHeight + fullExpandedHeight
      continue

    let totalItemHeight = currentItemHeight + fullExpandedHeight
    if currentY + totalItemHeight < listContentStart or currentY > listContentStart + listContentHeight:
      currentY += currentItemHeight + fullExpandedHeight
      continue

    if app.task != nil and app.task.cache.len > 0 and inListArea:
      let iconY = currentY + currentItemHeight / 2 - IconYOffset * s
      let trashX = w - margin - 60.0 * s
      let chevronX = w - margin - 30.0 * s

      if mx >= trashX and mx <= trashX + TrashIconSize * s and my >= iconY and my <= iconY + TrashIconSize * s:
        overListItem = true
        ui.hoverTrashIndex = i
        if not ui.lastCursorWasHand:
          ui.window.setCursor(csHand)
          ui.lastCursorWasHand = true
        if ui.window.mouseReleased:
          var totalSize: int64 = 0
          for entry in app.task.cache:
            totalSize += entry.size
          ui.confirmDialog.title = "Move to Trash"
          ui.confirmDialog.message = app.name & " (" & $app.task.cache.len & " items)"
          ui.confirmDialog.itemPath = ""
          ui.confirmDialog.itemSize = totalSize
          ui.confirmDialog.appIndex = i
          ui.confirmDialog.pathIndex = -1
          ui.confirmDialog.sm.sendDialogEvent(deShow)
          # Consume the mouseReleased event to prevent dialog from closing immediately
          ui.window.mouseReleased = false
      elif mx >= chevronX and mx <= chevronX + ChevronIconSize * s and my >= iconY and my <= iconY + ChevronIconSize * s:
        overListItem = true
        ui.hoverArrowIndex = i
        if not ui.lastCursorWasHand:
          ui.window.setCursor(csHand)
          ui.lastCursorWasHand = true
        if ui.window.mouseReleased:
          ui.apps[i].expanded = not ui.apps[i].expanded

    currentY += currentItemHeight

    if app.expanded and app.task != nil and app.task.cache.len > 0:
      let expandedItemHeight = ExpandedItemHeight * s
      let expandedY = currentY

      for j in 0 ..< app.task.cache.len:
        let rowY = expandedY + ExpandedItemPadding * s + j.float32 * expandedItemHeight
        let iconY = rowY + expandedItemHeight / 2 - DetailIconYOffset * s
        let trashX = w - margin - 60.0 * s
        let infoX = w - margin - 30.0 * s

        if mx >= trashX and mx <= trashX + DetailTrashIconSize * s and my >= iconY and my <= iconY + DetailTrashIconSize * s:
          overListItem = true
          ui.hoverTrashAppIndex = i
          ui.hoverTrashPathIndex = j
          if not ui.lastCursorWasHand:
            ui.window.setCursor(csHand)
            ui.lastCursorWasHand = true
          if ui.window.mouseReleased:
            let dirToClean = ui.apps[i].task.cache[j].name
            let sizeCleaned = ui.apps[i].task.cache[j].size
            ui.confirmDialog.title = "Move to Trash"
            ui.confirmDialog.message = extractFilename(dirToClean)
            ui.confirmDialog.itemPath = dirToClean
            ui.confirmDialog.itemSize = sizeCleaned
            ui.confirmDialog.appIndex = i
            ui.confirmDialog.pathIndex = j
            ui.confirmDialog.sm.sendDialogEvent(deShow)
            # Consume the mouseReleased event to prevent dialog from closing immediately
            ui.window.mouseReleased = false

        elif mx >= infoX and mx <= infoX + DetailInfoIconSize * s and my >= iconY and my <= iconY + DetailInfoIconSize * s:
          overListItem = true
          ui.hoverInfoAppIndex = i
          ui.hoverInfoPathIndex = j
          if not ui.lastCursorWasHand:
            ui.window.setCursor(csHand)
            ui.lastCursorWasHand = true
          if ui.window.mouseReleased:
            let projectDir = parentDir(app.task.cache[j].name)
            let description = getProjectDescription(projectDir)
            ui.infoDialog.projectPath = app.task.cache[j].name
            ui.infoDialog.description = if description.len > 0: description else: generateFileTree(app.task.cache[j].name)
            ui.infoDialog.sm.sendDialogEvent(deShow)
            # Consume the mouseReleased event to prevent dialog from closing immediately
            ui.window.mouseReleased = false

      currentY += fullExpandedHeight
  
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

proc updateDialogInput(ui: UI) =
  ## Update dialog input state (must be called before clearInputState)
  let mx = ui.window.mouseXScaled
  let my = ui.window.mouseYScaled
  let s = ui.scale
  let w = ui.fbWidth.float32
  let h = ui.fbHeight.float32

  # Handle info dialog input
  if ui.infoDialog.sm.isDialogVisible:
    let dialogW = min(InfoDialogWidth * s, w - InfoDialogMinMargin * s)
    let dialogH = InfoDialogHeight * s
    let dialogX = (w - dialogW) / 2
    let dialogY = (h - dialogH) / 2

    let btnW = InfoDialogButtonWidth * s
    let btnH = InfoDialogButtonHeight * s
    let btnX = dialogX + (dialogW - btnW) / 2
    let btnY = dialogY + dialogH - btnH - InfoDialogButtonYOffset * s

    let overCloseBtn = mx >= btnX and mx <= btnX + btnW and my >= btnY and my <= btnY + btnH
    ui.infoDialog.btnHover = overCloseBtn

    if overCloseBtn:
      if not ui.lastCursorWasHand:
        ui.window.setCursor(csHand)
        ui.lastCursorWasHand = true
      ui.infoDialog.btnPressed = ui.window.mousePressed
      if ui.window.mouseReleased:
        ui.infoDialog.sm.sendDialogEvent(deClose)
        return
    else:
      let overDialog = mx >= dialogX and mx <= dialogX + dialogW and my >= dialogY and my <= dialogY + dialogH
      if not overDialog and ui.window.mouseReleased:
        ui.infoDialog.sm.sendDialogEvent(deClose)
        return
      if ui.lastCursorWasHand:
        ui.window.setCursor(csArrow)
        ui.lastCursorWasHand = false

  # Handle confirm dialog input
  elif ui.confirmDialog.sm.isDialogVisible:
    let dialogW = ConfirmDialogWidth * s
    let dialogH = ConfirmDialogHeight * s
    let dialogX = (w - dialogW) / 2
    let dialogY = (h - dialogH) / 2

    let btnW = ConfirmDialogButtonWidth * s
    let btnH = ConfirmDialogButtonHeight * s
    let btnY = dialogY + dialogH - btnH - ConfirmDialogButtonYOffset * s
    let btnStartX = dialogX + (dialogW - (btnW * 2 + ConfirmDialogButtonSpacing * s)) / 2
    let cancelBtnX = btnStartX
    let confirmBtnX = btnStartX + btnW + ConfirmDialogButtonSpacing * s

    let overCancel = mx >= cancelBtnX and mx <= cancelBtnX + btnW and my >= btnY and my <= btnY + btnH
    let overConfirm = mx >= confirmBtnX and mx <= confirmBtnX + btnW and my >= btnY and my <= btnY + btnH

    ui.confirmDialog.btnHover = overCancel or overConfirm
    ui.confirmDialog.btnTarget = if overCancel: 2 elif overConfirm: 1 else: 0

    if overCancel or overConfirm:
      if not ui.lastCursorWasHand:
        ui.window.setCursor(csHand)
        ui.lastCursorWasHand = true
      ui.confirmDialog.btnPressed = ui.window.mousePressed
      if ui.window.mouseReleased:
        if overCancel:
          ui.confirmDialog.sm.sendDialogEvent(deClose)
        else:
          # Perform the trash action
          let i = ui.confirmDialog.appIndex
          let j = ui.confirmDialog.pathIndex
          let dirToClean = ui.confirmDialog.itemPath
          when defined(macosx):
            playTrashSound()

          if i == -1:
            ui.cleanAll()
          elif j == -1:
            if ui.apps[i].task != nil:
              ui.apps[i].task.startCleanAsync()
          else:
            if moveToTrash(dirToClean):
              ui.apps[i].task.cache.delete(j)
              ui.apps[i].cachedDisplayPaths.delete(j)
              ui.apps[i].cachedSizeTexts.delete(j)
              ui.apps[i].cachedLastAccessed.delete(j)
              ui.apps[i].cachedProjectDir.delete(j)
              ui.apps[i].cacheVersion = ui.apps[i].task.cache.len
          ui.confirmDialog.sm.sendDialogEvent(deClose)
        return
    else:
      let overDialog = mx >= dialogX and mx <= dialogX + dialogW and my >= dialogY and my <= dialogY + dialogH
      if not overDialog and ui.window.mouseReleased:
        ui.confirmDialog.sm.sendDialogEvent(deClose)
        return
      if ui.lastCursorWasHand:
        ui.window.setCursor(csArrow)
        ui.lastCursorWasHand = false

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

    # Update dialog input (must be before clearInputState)
    ui.updateDialogInput()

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
  ui.appStateMachine.sendEvent(aseStartScan)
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
  ui.appStateMachine.sendEvent(aseStartClean)
