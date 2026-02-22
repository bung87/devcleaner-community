import windy, pixie, chroma, std/[strutils, times, os, threadpool, options, tables]
import task, disk_info, filesize, scanner, config_loader, types, utils, theme, screen
import chronicles
import opengl
import nregex

# Import SVG support from pixie
import pixie/fileformats/svg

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
      let dirName = extractFilename(path)
      var m: RegexMatch
      if nregex.find(dirName, re, m):
        return true
  return false

proc getDetectedJetBrainsIDEs(allConfigs: seq[TaskConfig]): seq[(string, string)] =
  ## Return (name, pattern) pairs for JetBrains IDEs that have cache directories
  ## Uses patterns from builtin.scfg for consistency
  result = @[]
  
  # Build map of name -> pattern from configs
  var patternMap = initTable[string, string]()
  for config in allConfigs:
    if config.name in JetBrainsIDENames:
      if config.search.isSome:
        patternMap[config.name] = config.search.get.regexPattern
  
  var futures: seq[FlowVar[bool]] = @[]
  var names: seq[string] = @[]
  
  # Spawn parallel checks for all IDEs with known patterns
  for name in JetBrainsIDENames:
    if name in patternMap:
      names.add(name)
      futures.add(spawn checkJetBrainsCacheExists(name, patternMap[name]))
  
  # Collect results
  for i, name in names:
    if ^futures[i]:
      if name in patternMap:
        result.add((name, patternMap[name]))

# System cursor and menu support on macOS - using darwin library
import darwin/app_kit
import darwin/foundation
import darwin/objc/runtime

proc setupMacOSMenu*(appName: string, version: string) =
  # Get shared application
  let app = NSApplication.sharedApplication()

  # Create main menu
  let mainMenu = NSMenu.alloc().initWithTitle(NSString.withUTF8String("")).autorelease()

  # Create App menu
  let nilSel = cast[SEL](pointer(nil))
  let appMenuItem = NSMenuItem.alloc().initWithTitle(NSString.withUTF8String(appName), nilSel, NSString.withUTF8String("")).autorelease()

  # Create app submenu
  let appSubmenu = NSMenu.alloc().initWithTitle(NSString.withUTF8String(appName)).autorelease()

  # Add About menu item - use orderFrontStandardAboutPanel which is a standard AppKit method
  let aboutTitle = NSString.withUTF8String("About " & appName)
  let aboutItem = NSMenuItem.alloc().initWithTitle(aboutTitle, sel_registerName("orderFrontStandardAboutPanel:"), NSString.withUTF8String("")).autorelease()
  aboutItem.setTarget(app)
  appSubmenu.addItem(aboutItem)

  # Add separator
  appSubmenu.addItem(NSMenuItem.separatorItem())

  # Add Quit menu item
  let quitTitle = NSString.withUTF8String("Quit " & appName)
  let quitItem = NSMenuItem.alloc().initWithTitle(quitTitle, sel_registerName("terminate:"), NSString.withUTF8String("q")).autorelease()
  quitItem.setTarget(app)
  appSubmenu.addItem(quitItem)

  # Set submenu and add to main menu
  appMenuItem.setSubmenu(appSubmenu)
  mainMenu.addItem(appMenuItem)

  # Set main menu
  app.setMainMenu(mainMenu)

proc setSystemPointingHandCursor() =
  let cursor = pointingHandCursor()
  cursor.setCurrent()

proc setSystemArrowCursor() =
  let cursor = arrowCursor()
  cursor.setCurrent()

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

  ButtonState = enum
    bsNormal
    bsHover
    bsPressed

  AboutDialogState = enum
    adsHidden
    adsVisible
    adsClosing

type
  IconVariant = object
    default: Image
    hover: Image

  IconSet = object
    trash: IconVariant
    chevronDown: IconVariant
    chevronRight: IconVariant

  UI* = ref object
    window*: Window
    image*: Image
    ctx*: Context
    appState: AppState
    apps: seq[AppEntry]
    diskInfo: DiskInfo
    scrollOffset: float32
    onScan*, onClean*: proc()
    textureId: GLuint
    vao, vbo, ebo: GLuint
    shaderProgram: GLuint
    buttonState: ButtonState
    mouseX, mouseY: float32
    icons: IconSet
    hoverTrashIndex: int  # -1 means no hover, otherwise index of app
    hoverArrowIndex: int  # -1 means no hover
    aboutDialog: AboutDialogState
    aboutDialogAnim: float32  # Animation progress 0.0-1.0
    appVersion: string
    scanProgress: float32  # 0.0-1.0 progress for scanning
    scanStartTime: float64  # For animation timing
    theme: ThemeColors  # Current color theme
    isDarkMode: bool  # Current dark mode state
    lastThemeCheck: float64  # Last time we checked for theme changes
    windowWidth: int  # Current window width
    windowHeight: int  # Current window height
    scale: float32  # Content scale factor for Retina displays
    iconSize: int  # Scaled icon size
    lastCursorWasHand: bool  # Track last cursor state to avoid redundant cursor calls

# Vertex shader - using OpenGL 3.2 Core Profile
const vertexShaderSource = """
#version 150 core
in vec2 aPos;
in vec2 aTexCoord;
out vec2 TexCoord;
void main() {
    gl_Position = vec4(aPos, 0.0, 1.0);
    TexCoord = aTexCoord;
}
"""

# Fragment shader
const fragmentShaderSource = """
#version 150 core
in vec2 TexCoord;
out vec4 FragColor;
uniform sampler2D ourTexture;
void main() {
    FragColor = texture(ourTexture, TexCoord);
}
"""

proc compileShader(source: cstring, shaderType: GLenum): GLuint =
  result = glCreateShader(shaderType)
  var src = source
  var len = source.len.GLint
  var srcArray = cast[cstringArray](addr(src))
  glShaderSource(result, 1.GLsizei, srcArray, addr(len))
  glCompileShader(result)
  
  var success: GLint
  glGetShaderiv(result, GL_COMPILE_STATUS, addr(success))
  if success == 0:
    var logLen: GLint
    glGetShaderiv(result, GL_INFO_LOG_LENGTH, addr(logLen))
    var log = newString(logLen.int)
    glGetShaderInfoLog(result, logLen, nil, log.cstring)
    echo "Shader compilation error: ", log
    glDeleteShader(result)
    return 0

proc createShaderProgram(): GLuint =
  let vertexShader = compileShader(vertexShaderSource.cstring, GL_VERTEX_SHADER)
  let fragmentShader = compileShader(fragmentShaderSource.cstring, GL_FRAGMENT_SHADER)
  
  if vertexShader == 0 or fragmentShader == 0:
    return 0
  
  result = glCreateProgram()
  glAttachShader(result, vertexShader)
  glAttachShader(result, fragmentShader)
  glLinkProgram(result)
  
  var success: GLint
  glGetProgramiv(result, GL_LINK_STATUS, addr(success))
  if success == 0:
    var logLen: GLint
    glGetProgramiv(result, GL_INFO_LOG_LENGTH, addr(logLen))
    var log = newString(logLen.int)
    glGetProgramInfoLog(result, logLen, nil, log.cstring)
    echo "Program linking error: ", log
    glDeleteProgram(result)
    return 0
  
  glDeleteShader(vertexShader)
  glDeleteShader(fragmentShader)

proc loadSvgIcon(path: string, size: int, color: string): Image =
  ## Load an SVG icon with a specific color and render it to an image
  try:
    var svgData = readFile(path)
    # Replace currentColor with the specified color
    svgData = svgData.replace("currentColor", color)
    let svg = parseSvg(svgData, size, size)
    result = newImage(svg)
  except CatchableError as e:
    debug "Failed to load SVG icon", path = path, error = e.msg
    # Return a placeholder transparent image
    result = newImage(size, size)

proc loadSvgIconVariant(path: string, size: int, defaultColor, hoverColor: string): IconVariant =
  ## Load an SVG icon with default and hover colors
  result.default = loadSvgIcon(path, size, defaultColor)
  result.hover = loadSvgIcon(path, size, hoverColor)

proc newUI*(): UI =
  # Create window with logical size (larger for better usability)
  let window = newWindow("MacDevCleaner", ivec2(1200, 800))

  # Scale window size by content scale for Retina displays
  # This ensures the window has the same physical size on all displays
  let scale = window.contentScale
  window.size = (window.size.vec2 * scale).ivec2

  # Get physical window size for rendering
  let windowSize = window.size
  let physicalWidth = windowSize.x
  let physicalHeight = windowSize.y
  let image = newImage(physicalWidth, physicalHeight)
  let ctx = newContext(image)

  # Set default font - use SF Pro font (scaled for Retina)
  # Apple HIG: Body 13pt as default text size
  ctx.font = "/Library/Fonts/SF-Pro.ttf"
  ctx.fontSize = 13.0 * scale
  
  # Initialize OpenGL
  window.makeContextCurrent()
  loadExtensions()
  
  # Create shader program
  let shaderProgram = createShaderProgram()
  if shaderProgram == 0:
    echo "Failed to create shader program"
  
  # Create VAO, VBO, EBO
  var vao, vbo, ebo: GLuint
  glGenVertexArrays(1, addr(vao))
  glGenBuffers(1, addr(vbo))
  glGenBuffers(1, addr(ebo))
  
  # Create texture
  var textureId: GLuint
  glGenTextures(1, addr(textureId))
  glBindTexture(GL_TEXTURE_2D, textureId)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
  
  # Detect initial dark mode state
  let darkMode = isDarkMode()
  
  # Load SVG icons with theme-appropriate colors (scaled for Retina)
  let (defaultColor, hoverColor) = if darkMode:
      ("#A0A0A0", "#D0D0D0")  # Lighter gray for dark mode
    else:
      ("#808080", "#404040")  # Darker gray for light mode
  let iconSize = (BaseIconSize.float32).int
  let icons = IconSet(
    trash: loadSvgIconVariant("assets/icons/trash.svg", iconSize, defaultColor, hoverColor),
    chevronDown: loadSvgIconVariant("assets/icons/chevron-down.svg", iconSize, defaultColor, hoverColor),
    chevronRight: loadSvgIconVariant("assets/icons/chevron-right.svg", iconSize, defaultColor, hoverColor)
  )
  
  # Select initial theme
  let theme = if darkMode: getDarkTheme() else: getLightTheme()
  
  result = UI(
    window: window,
    image: image,
    ctx: ctx,
    appState: asScan,
    apps: @[],
    diskInfo: getDiskSpaceInfo(),
    scrollOffset: 0,
    textureId: textureId,
    vao: vao,
    vbo: vbo,
    ebo: ebo,
    shaderProgram: shaderProgram,
    buttonState: bsNormal,
    mouseX: 0,
    mouseY: 0,
    icons: icons,
    hoverTrashIndex: -1,
    hoverArrowIndex: -1,
    aboutDialog: adsHidden,
    aboutDialogAnim: 0.0,
    appVersion: "1.0.0",
    scanProgress: 0.0,
    scanStartTime: 0.0,
    theme: theme,
    isDarkMode: darkMode,
    lastThemeCheck: epochTime(),
    windowWidth: physicalWidth,
    windowHeight: physicalHeight,
    scale: scale,
    iconSize: iconSize
  )

proc createTaskForIDE(ui: UI, name, icon: string) =
  ## Create a task for a JetBrains IDE with dynamic config
  var config = newTaskConfig(name, ctProject)
  config.icon = icon
  # Create SearchConfig with kind set first (required for variant object)
  var searchConfig = SearchConfig(kind: stRegex)
  searchConfig.searchType = stRegex
  searchConfig.base = "~/Library/Caches/JetBrains"
  searchConfig.regexPattern = name & ".*"
  searchConfig.regexSkipHiddenExcept = @[]
  config.search = some(searchConfig)
  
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
        for i, app in ui.apps:
          if app.name == state.app:
            if state.total == 0:
              ui.apps[i].status = "Nothing found"
            else:
              ui.apps[i].status = fileSizeHumanReadable(state.total)
            break
        ui.diskInfo = getDiskSpaceInfo()
      of ttClean:
        for i, app in ui.apps:
          if app.name == state.app:
            ui.apps[i].status = "cleaned"
            break
        ui.diskInfo = getDiskSpaceInfo()
  
  ui.apps.add(AppEntry(name: name, icon: icon, status: "", detected: true, task: task))

proc initTasks*(ui: UI) =
  # Load regular configs first
  let configs = loadConfigFile(ConfigPath)
  
  # Track which IDE names are already configured
  var configuredNames: seq[string] = @[]

  for config in configs:
    if not shouldShowDirective(config):
      continue
    
    # Track configured names for deduplication
    configuredNames.add(config.name)
    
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
          for i, app in ui.apps:
            if app.name == state.app:
              if state.total == 0:
                ui.apps[i].status = "Nothing found"
              else:
                ui.apps[i].status = fileSizeHumanReadable(state.total)
              break
          ui.diskInfo = getDiskSpaceInfo()
        of ttClean:
          for i, app in ui.apps:
            if app.name == state.app:
              ui.apps[i].status = "cleaned"
              break
          ui.diskInfo = getDiskSpaceInfo()

    ui.apps.add(AppEntry(name: config.name, icon: config.icon, status: "", detected: true, task: task))
  
  # Dynamically detect JetBrains IDEs that aren't already configured
  let detectedIDEs = getDetectedJetBrainsIDEs(configs)
  for (name, pattern) in detectedIDEs:
    if name notin configuredNames:
      # Use default icon (will be overridden by builtin.scfg if present)
      ui.createTaskForIDE(name, "💻")

proc scanAll*(ui: UI) =
  ui.appState = asScanning
  ui.scanStartTime = epochTime()
  ui.scanProgress = 0.0
  for app in ui.apps.mitems:
    if app.detected and app.task != nil:
      app.status = "scanning..."
      app.task.scan()

proc pollTaskProgress*(ui: UI) =
  ## Poll all tasks for progress updates (both scan and clean)
  var allScanDone = true
  var allCleanDone = true
  
  for app in ui.apps.mitems:
    if app.detected and app.task != nil:
      if app.task.isScanning:
        allScanDone = false
        discard app.task.pollMessages(ttScan)
      if app.task.isCleaning:
        allCleanDone = false
        discard app.task.pollMessages(ttClean)

  # If all scans are done and we were in scanning state, transition to clean state
  if allScanDone and ui.appState == asScanning:
    # Check if any tasks have cache (found items to clean)
    var hasItemsToClean = false
    for app in ui.apps:
      if app.detected and app.task != nil and app.task.cache.len > 0:
        hasItemsToClean = true
        break
    if hasItemsToClean:
      ui.appState = asClean
    else:
      ui.appState = asScan

proc cleanAll*(ui: UI) =
  for app in ui.apps.mitems:
    if app.detected and app.task != nil:
      app.task.startCleanAsync()
  ui.appState = asScan

proc drawBackground(ui: UI) =
  let ctx = ui.ctx
  let w = ui.image.width.float32
  let h = ui.image.height.float32
  
  ctx.fillStyle = ui.theme.background
  ctx.fillRect(0, 0, w, h)

proc drawDiskInfo(ui: UI) =
  let ctx = ui.ctx
  let s = ui.scale
  let info = ui.diskInfo.formatDiskInfo()

  # Draw title as part of disk info section - Apple HIG: Headline 17pt
  ctx.fillStyle = ui.theme.textMuted
  ctx.fontSize = 17.0 * s
  ctx.fillText("Storage", 30.0 * s, 60.0 * s)

  # Load and draw disk icon (scaled to 48x48)
  try:
    let icon = readImage("assets/icons/Disk-HD-Apple-icon.png")
    let iconSize = (48.0 * s).int
    let scaledIcon = icon.resize(iconSize, iconSize)
    ctx.drawImage(scaledIcon, 26.0 * s, 86.0 * s)
  except CatchableError as e:
    debug "Failed to load disk icon", error = e.msg
    # Fallback to circle if icon fails to load
    ctx.fillStyle = ui.theme.border
    ctx.fillCircle(circle(vec2(50.0 * s, 110.0 * s), 24.0 * s))

  # Apple HIG: Body 13pt for data values
  ctx.fillStyle = ui.theme.textSecondary
  ctx.fontSize = 13.0 * s
  ctx.fillText("Total: " & info.total, 90.0 * s, 100.0 * s)
  ctx.fillText("Free: " & info.free, 90.0 * s, 125.0 * s)

proc drawArrow(ui: UI, x, y: float32, expanded: bool, isHovered: bool) =
  ## Draw a macOS-style disclosure triangle (chevron) using SVG icon
  let iconVariant = if expanded: ui.icons.chevronDown else: ui.icons.chevronRight
  # Select default or hover version based on hover state
  let icon = if isHovered: iconVariant.hover else: iconVariant.default
  ui.ctx.drawImage(icon, x, y)

proc drawTrashIcon(ui: UI, x, y: float32, isHovered: bool) =
  ## Draw a macOS-style trash can icon using SVG
  # Select default or hover version based on hover state
  let icon = if isHovered: ui.icons.trash.hover else: ui.icons.trash.default
  ui.ctx.drawImage(icon, x, y)

proc drawSpinner(ui: UI, x, y: float32, size: float32, progress: float32) =
  ## Draw a spinning progress indicator
  let ctx = ui.ctx
  let segments = 8
  let angleStep = 2.0 * PI / segments.float32
  let accent = ui.theme.accent
  
  for i in 0..<segments:
    let angle = i.float32 * angleStep + progress * 2.0 * PI
    let alpha = 0.3 + 0.7 * ((i.float32 + progress * segments.float32) mod segments.float32) / segments.float32
    let cx = x + size/2 + cos(angle) * size/3
    let cy = y + size/2 + sin(angle) * size/3
    
    ctx.fillStyle = color(accent.r, accent.g, accent.b, alpha)
    ctx.fillCircle(circle(vec2(cx, cy), size/8))

proc drawAppList(ui: UI) =
  let ctx = ui.ctx
  let w = ui.image.width.float32
  let h = ui.image.height.float32
  let s = ui.scale
  let startY = 160.0 * s
  # Apple HIG: Row height for Body 13pt - 34pt total (13pt text + 10.5pt padding top/bottom)
  let itemHeight = 34.0 * s
  let expandedItemHeight = 22.0 * s
  let margin = 20.0 * s
  let containerWidth = w - margin * 2
  let containerHeight = h - startY - margin
  let cornerRadius = 10.0 * s
  
  # macOS-style list background with theme-aware colors
  ctx.fillStyle = ui.theme.listBackground
  ctx.fillRoundedRect(rect(margin, startY, containerWidth, containerHeight), cornerRadius)
  
  # Add subtle border - inset by half line width to avoid clipping at edges
  ctx.strokeStyle = ui.theme.border
  ctx.lineWidth = 1.0
  let inset = 0.5  # Half of lineWidth
  ctx.roundedRect(margin + inset, startY + inset, containerWidth - inset * 2, containerHeight - inset * 2, 
                  cornerRadius, cornerRadius, cornerRadius, cornerRadius)
  ctx.stroke()

  # Apple HIG: Body 13pt for list items
  ctx.fontSize = 13.0 * s
  var currentY = startY + 8.0 * s

  # Calculate overall scan progress and find max name width for alignment
  var scanningCount = 0
  var completedCount = 0
  var maxNameWidth = 0.0
  for app in ui.apps:
    if app.task.isScanning:
      scanningCount += 1
    elif app.status.len > 0 and app.status != "scanning...":
      completedCount += 1
    let nameMetrics = ctx.measureText(app.name)
    if nameMetrics.width > maxNameWidth:
      maxNameWidth = nameMetrics.width

  let nameX = margin + 15.0 * s
  let statusX = nameX + maxNameWidth + 20.0 * s  # 20px gap after longest name

  for i, app in ui.apps:
    let y = currentY
    let rowCenterY = y + itemHeight / 2  # Center of the row

    # Draw alternating row background for macOS-style - full height, no gaps
    if i mod 2 == 0:
      ctx.fillStyle = ui.theme.rowBackgroundAlt
      ctx.fillRect(margin + 2.0 * s, y, containerWidth - 4.0 * s, itemHeight)

    # Draw arrow toggle (only show if scan is done and has cache items)
    # Icon is ui.iconSize x ui.iconSize, so center it vertically: rowCenterY - ui.iconSize/2
    let canExpand = not app.task.isScanning and app.task.cache.len > 0
    if canExpand:
      let isArrowHovered = ui.hoverArrowIndex == i
      drawArrow(ui, margin + containerWidth - 28.0 * s, rowCenterY - ui.iconSize.float32 / 2, app.expanded, isArrowHovered)

    # App name - vertically centered
    ctx.fillStyle = ui.theme.textPrimary
    ctx.fillText(app.name, nameX, rowCenterY + 4.0 * s)

    # Status text - vertically centered, positioned after longest name with gap
    # Apple HIG: Callout 12pt for secondary info
    var statusTextWidth = 0.0
    if app.status.len > 0:
      ctx.fillStyle = ui.theme.textMuted
      ctx.fontSize = 12.0 * s
      let statusText = app.status
      let metrics = ctx.measureText(statusText)
      statusTextWidth = metrics.width
      ctx.fillText(statusText, statusX, rowCenterY + 3.0 * s)
      ctx.fontSize = 13.0 * s

    # Draw spinner if scanning (positioned after status text with gap)
    if app.task.isScanning:
      let spinnerProgress = (epochTime() - ui.scanStartTime).float32 mod 1.0
      let spinnerSize = 16.0 * s
      let spinnerX = statusX + statusTextWidth + 12.0 * s  # 12px gap after status text
      drawSpinner(ui, spinnerX, rowCenterY - spinnerSize / 2, spinnerSize, spinnerProgress)

    # Draw trash icon for cleaning specific app (show when scan is done and has cache)
    # Icon is ui.iconSize x ui.iconSize, center it vertically: rowCenterY - ui.iconSize/2
    let canClean = not app.task.isScanning and app.task.cache.len > 0
    if canClean:
      let isTrashHovered = ui.hoverTrashIndex == i
      drawTrashIcon(ui, margin + containerWidth - 62.0 * s, rowCenterY - ui.iconSize.float32 / 2, isTrashHovered)

    # Draw subtle separator line - macOS style (very light)
    # Draw at the bottom of the current row (at y + itemHeight)
    if i < ui.apps.len - 1:
      ctx.strokeStyle = ui.theme.separator
      ctx.lineWidth = 0.5 * s
      ctx.strokeSegment(segment(vec2(margin + 15.0 * s, y + itemHeight), vec2(margin + containerWidth - 15.0 * s, y + itemHeight)))

    # Move to next row position
    currentY += itemHeight

    # Draw expanded details if expanded
    # Apple HIG: Footnote 10pt for detailed info
    if app.expanded and app.task.cache.len > 0:
      ctx.fontSize = 10.0 * s
      for cacheItem in app.task.cache:
        ctx.fillStyle = ui.theme.textMuted
        # Show full path (no truncation with wide container)
        ctx.fillText(cacheItem.dir & " " & fileSizeHumanReadable(cacheItem.size), margin + 25.0 * s, currentY + 12.0 * s)
        currentY += expandedItemHeight
      ctx.fontSize = 13.0 * s

proc drawRoundedRect(ctx: Context, x, y, w, h, r: float32) =
  ## Draw a rounded rectangle
  let r2 = min(r, min(w, h) / 2)  # Ensure radius doesn't exceed half the smaller dimension
  
  # Draw center rectangle
  ctx.fillRect(x + r2, y, w - r2 * 2, h)
  ctx.fillRect(x, y + r2, w, h - r2 * 2)
  
  # Draw four corners as circles
  ctx.fillCircle(circle(vec2(x + r2, y + r2), r2))  # Top-left
  ctx.fillCircle(circle(vec2(x + w - r2, y + r2), r2))  # Top-right
  ctx.fillCircle(circle(vec2(x + r2, y + h - r2), r2))  # Bottom-left
  ctx.fillCircle(circle(vec2(x + w - r2, y + h - r2), r2))  # Bottom-right

proc drawMainButton(ui: UI) =
  let ctx = ui.ctx
  let w = ui.image.width.float32
  let s = ui.scale

  let btnX = w / 2 - 90.0 * s
  let btnY = 92.0 * s
  let btnW = 180.0 * s
  let btnH = 40.0 * s
  let cornerRadius = 6.0 * s
  
  # Use theme-aware accent colors
  var gradientTop: Color
  var gradientBottom: Color
  var borderColor: Color
  var textColor: Color
  
  case ui.buttonState
  of bsNormal:
    gradientTop = ui.theme.accentHover
    gradientBottom = ui.theme.accent
    borderColor = ui.theme.accentPressed
    textColor = color(1, 1, 1)  # Always white
  of bsHover:
    gradientTop = ui.theme.accentHover
    gradientBottom = ui.theme.accentHover
    borderColor = ui.theme.accent
    textColor = color(1, 1, 1)  # Always white
  of bsPressed:
    gradientTop = ui.theme.accentPressed
    gradientBottom = ui.theme.accent
    borderColor = ui.theme.accentPressed
    textColor = color(1, 1, 1)  # Always white
  
  # Draw subtle shadow (macOS buttons have very subtle shadows)
  ctx.fillStyle = color(0, 0, 0, 0.15)
  drawRoundedRect(ctx, btnX, btnY + 1.0 * s, btnW, btnH, cornerRadius)

  # Create linear gradient paint for button background
  var gradientPaint = newPaint(LinearGradientPaint)
  gradientPaint.gradientHandlePositions = @[
    vec2(btnX, btnY),           # Gradient start (top)
    vec2(btnX, btnY + btnH)     # Gradient end (bottom)
  ]
  gradientPaint.gradientStops = @[
    colorStop(gradientTop, 0.0),     # Top color at position 0
    colorStop(gradientBottom, 1.0)   # Bottom color at position 1
  ]

  # Draw gradient background with rounded corners using path
  ctx.fillStyle = gradientPaint
  ctx.beginPath()
  ctx.roundedRect(btnX, btnY, btnW, btnH, cornerRadius, cornerRadius, cornerRadius, cornerRadius)
  ctx.fill()

  # Draw subtle border around the entire button
  ctx.strokeStyle = borderColor
  ctx.lineWidth = 0.5 * s
  ctx.roundedRect(btnX, btnY, btnW, btnH, cornerRadius, cornerRadius, cornerRadius, cornerRadius)
  ctx.stroke()

  # Draw text - macOS uses SF Pro Text, medium weight, centered
  ctx.fillStyle = textColor
  ctx.fontSize = 17.0 * s

  let btnText = case ui.appState
    of asScan: "Scan"
    of asScanning: "Scanning..."
    of asClean: "Clean"

  # Center text horizontally and vertically using actual text metrics
  let textMetrics = ctx.measureText(btnText)
  let textWidth = textMetrics.width
  let textX = btnX + (btnW - textWidth) / 2
  let textY = btnY + 27.0 * s  # Vertically centered in 40px button (baseline offset)
  ctx.fillText(btnText, textX, textY)

proc drawAboutDialog(ui: UI) =
  if ui.aboutDialog == adsHidden:
    return

  let ctx = ui.ctx
  let w = ui.image.width.float32
  let h = ui.image.height.float32
  let s = ui.scale

  # Dialog dimensions
  let dialogW = 320.0 * s
  let dialogH = 200.0 * s
  let dialogX = (w - dialogW) / 2
  let dialogY = (h - dialogH) / 2
  let cornerRadius = 12.0 * s

  # Draw semi-transparent overlay
  let alpha = ui.aboutDialogAnim * ui.theme.overlay.a
  ctx.fillStyle = color(ui.theme.overlay.r, ui.theme.overlay.g, ui.theme.overlay.b, alpha)
  ctx.fillRect(0, 0, w, h)

  # Draw dialog background with shadow
  let shadowOffset = 4.0 * s * ui.aboutDialogAnim
  ctx.fillStyle = color(0, 0, 0, 0.15 * ui.aboutDialogAnim)
  ctx.fillRoundedRect(rect(dialogX + shadowOffset, dialogY + shadowOffset, dialogW, dialogH), cornerRadius)

  # Draw dialog background
  ctx.fillStyle = ui.theme.dialogBackground
  ctx.fillRoundedRect(rect(dialogX, dialogY, dialogW, dialogH), cornerRadius)

  # Draw border
  ctx.strokeStyle = ui.theme.border
  ctx.lineWidth = 1.0 * s
  ctx.roundedRect(dialogX, dialogY, dialogW, dialogH, cornerRadius, cornerRadius, cornerRadius, cornerRadius)
  ctx.stroke()

  # Draw app icon placeholder
  ctx.fillStyle = ui.theme.rowBackgroundAlt
  ctx.fillCircle(circle(vec2(dialogX + dialogW/2, dialogY + 55.0 * s), 32.0 * s))
  ctx.fillStyle = ui.theme.textPrimary
  # Apple HIG: Title 1 (28pt) for emoji/icon
  ctx.fontSize = 28.0 * s
  ctx.fillText("🧹", dialogX + dialogW/2 - 12.0 * s, dialogY + 65.0 * s)

  # Draw app name - Apple HIG: Title 3 (20pt) for dialog titles
  ctx.fillStyle = ui.theme.textPrimary
  ctx.fontSize = 20.0 * s
  let appName = "MacDevCleaner"
  let nameMetrics = ctx.measureText(appName)
  ctx.fillText(appName, dialogX + (dialogW - nameMetrics.width) / 2, dialogY + 105.0 * s)

  # Draw version - Apple HIG: Body (13pt)
  ctx.fillStyle = ui.theme.textMuted
  ctx.fontSize = 13.0 * s
  let versionText = "Version " & ui.appVersion
  let versionMetrics = ctx.measureText(versionText)
  ctx.fillText(versionText, dialogX + (dialogW - versionMetrics.width) / 2, dialogY + 125.0 * s)

  # Draw copyright - Apple HIG: Footnote (10pt) for small print
  ctx.fillStyle = ui.theme.textMuted
  ctx.fontSize = 10.0 * s
  let copyrightText = "© 2024 MacDevCleaner"
  let copyrightMetrics = ctx.measureText(copyrightText)
  ctx.fillText(copyrightText, dialogX + (dialogW - copyrightMetrics.width) / 2, dialogY + 150.0 * s)

  # Draw OK button
  let btnW = 100.0 * s
  let btnH = 32.0 * s
  let btnX = dialogX + (dialogW - btnW) / 2
  let btnY = dialogY + dialogH - 48.0 * s

  # Button background
  ctx.fillStyle = ui.theme.buttonBackground
  ctx.fillRoundedRect(rect(btnX, btnY, btnW, btnH), 6.0 * s)
  ctx.strokeStyle = ui.theme.border
  ctx.lineWidth = 0.5 * s
  ctx.roundedRect(btnX, btnY, btnW, btnH, 6.0 * s, 6.0 * s, 6.0 * s, 6.0 * s)
  ctx.stroke()

  # Button text - Apple HIG: Body (13pt) for button labels
  ctx.fillStyle = ui.theme.textPrimary
  ctx.fontSize = 13.0 * s
  let okText = "OK"
  let okMetrics = ctx.measureText(okText)
  ctx.fillText(okText, btnX + (btnW - okMetrics.width) / 2, btnY + 16.0 * s)

proc isAboutDialogAnimating*(ui: UI): bool =
  ## Check if the about dialog is currently animating
  case ui.aboutDialog
  of adsVisible:
    return ui.aboutDialogAnim < 1.0
  of adsClosing:
    return true
  of adsHidden:
    return false

proc isScanning*(ui: UI): bool =
  ## Check if any app is currently scanning
  return ui.appState == asScanning

proc updateAboutDialogAnimation(ui: UI) =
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
  ui.aboutDialog = adsVisible
  ui.aboutDialogAnim = 0.0

proc updateTheme*(ui: UI) =
  ## Check system dark mode and update theme if changed
  let currentDarkMode = isDarkMode()
  if currentDarkMode != ui.isDarkMode:
    ui.isDarkMode = currentDarkMode
    ui.theme = if currentDarkMode: getDarkTheme() else: getLightTheme()
    # Reload icons with theme-appropriate colors
    let (defaultColor, hoverColor) = if currentDarkMode:
        ("#A0A0A0", "#D0D0D0")
      else:
        ("#808080", "#404040")
    ui.icons = IconSet(
      trash: loadSvgIconVariant("assets/icons/trash.svg", ui.iconSize, defaultColor, hoverColor),
      chevronDown: loadSvgIconVariant("assets/icons/chevron-down.svg", ui.iconSize, defaultColor, hoverColor),
      chevronRight: loadSvgIconVariant("assets/icons/chevron-right.svg", ui.iconSize, defaultColor, hoverColor)
    )

proc closeAboutDialog(ui: UI) =
  ui.aboutDialog = adsClosing

proc handleAboutDialogClick(ui: UI, x, y: float32): bool =
  if ui.aboutDialog != adsVisible:
    return false

  let w = ui.image.width.float32
  let h = ui.image.height.float32
  let s = ui.scale
  let dialogW = 320.0 * s
  let dialogH = 200.0 * s
  let dialogX = (w - dialogW) / 2
  let dialogY = (h - dialogH) / 2
  let btnW = 80.0 * s
  let btnH = 24.0 * s
  let btnX = dialogX + (dialogW - btnW) / 2
  let btnY = dialogY + dialogH - 40.0 * s
  
  # Check if click is on OK button
  if x >= btnX and x <= btnX + btnW and y >= btnY and y <= btnY + btnH:
    ui.closeAboutDialog()
    return true
  
  # Check if click is outside dialog (close it)
  if x < dialogX or x > dialogX + dialogW or y < dialogY or y > dialogY + dialogH:
    ui.closeAboutDialog()
    return true
  
  return true

proc renderGL(ui: UI) =
  let w = ui.image.width
  let h = ui.image.height
  
  # Make context current
  ui.window.makeContextCurrent()
  
  # Upload image data to texture directly from pixie's data buffer
  # Pixie stores data as seq[ColorRGBX] which is 4 bytes per pixel (RGBA)
  glBindTexture(GL_TEXTURE_2D, ui.textureId)
  if ui.image.data.len > 0:
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA.GLint, GLsizei(w), GLsizei(h), 0, GL_RGBA, GL_UNSIGNED_BYTE, ui.image.data[0].addr)
  
  # Clear
  glClearColor(0.0, 0.0, 0.0, 1.0)
  glClear(GL_COLOR_BUFFER_BIT)
  
  # Use shader program
  glUseProgram(ui.shaderProgram)
  
  # Bind VAO
  glBindVertexArray(ui.vao)
  
  # Setup vertices for full-screen quad (flipped Y for correct texture orientation)
  var vertices: array[16, GLfloat] = [
    # Position      # TexCoord
    -1.0'f32, -1.0'f32, 0.0'f32, 1.0'f32,  # bottom-left
     1.0'f32, -1.0'f32, 1.0'f32, 1.0'f32,  # bottom-right
     1.0'f32,  1.0'f32, 1.0'f32, 0.0'f32,  # top-right
    -1.0'f32,  1.0'f32, 0.0'f32, 0.0'f32   # top-left
  ]
  
  var indices: array[6, GLuint] = [
    0'u32, 1'u32, 2'u32,  # first triangle
    0'u32, 2'u32, 3'u32   # second triangle
  ]
  
  # Upload vertex data
  glBindBuffer(GL_ARRAY_BUFFER, ui.vbo)
  glBufferData(GL_ARRAY_BUFFER, vertices.sizeof, vertices.addr, GL_STATIC_DRAW)
  
  # Upload index data
  glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, ui.ebo)
  glBufferData(GL_ELEMENT_ARRAY_BUFFER, indices.sizeof, indices.addr, GL_STATIC_DRAW)
  
  # Setup vertex attributes
  let posLoc = glGetAttribLocation(ui.shaderProgram, "aPos")
  glEnableVertexAttribArray(posLoc.GLuint)
  glVertexAttribPointer(posLoc.GLuint, 2, 0x1406.GLenum, GL_FALSE.GLboolean, 4 * sizeof(GLfloat).GLsizei, nil)
  
  let texCoordLoc = glGetAttribLocation(ui.shaderProgram, "aTexCoord")
  glEnableVertexAttribArray(texCoordLoc.GLuint)
  glVertexAttribPointer(texCoordLoc.GLuint, 2, 0x1406.GLenum, GL_FALSE.GLboolean, 4 * sizeof(GLfloat).GLsizei, cast[pointer](2 * sizeof(GLfloat)))
  
  # Draw
  glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, nil)
  
  # Cleanup
  glBindVertexArray(0)
  glUseProgram(0)

  # Swap buffers
  ui.window.swapBuffers()

proc handleResize*(ui: UI, newWidth, newHeight: int) =
  ## Handle window resize by updating internal dimensions and recreating resources
  if newWidth == ui.windowWidth and newHeight == ui.windowHeight:
    return

  ui.windowWidth = newWidth
  ui.windowHeight = newHeight

  # Update scale factor from window
  ui.scale = ui.window.contentScale

  # Recreate the image with new dimensions
  ui.image = newImage(newWidth, newHeight)
  ui.ctx = newContext(ui.image)

  # Set default font (scaled for Retina)
  # Apple HIG: Body 13pt as default text size
  ui.ctx.font = "/Library/Fonts/SF-Pro.ttf"
  ui.ctx.fontSize = 13.0 * ui.scale

  # Update OpenGL viewport
  glViewport(0, 0, GLsizei(newWidth), GLsizei(newHeight))

proc draw*(ui: UI) =
  # Check for theme changes only every second (not every frame)
  let now = epochTime()
  if now - ui.lastThemeCheck > 1.0:
    ui.lastThemeCheck = now
    ui.updateTheme()


  # Poll for task progress updates
  ui.pollTaskProgress()

  # Update about dialog animation
  ui.updateAboutDialogAnimation()

  ui.drawBackground()
  ui.drawDiskInfo()
  ui.drawAppList()
  ui.drawMainButton()
  ui.drawAboutDialog()

  ui.renderGL()

type
  HitTestResult = enum
    htNone, htArrow, htTrash

proc hitTestAppList(ui: UI, x, y: float32, appIndex: var int): HitTestResult =
  ## Test if point (x,y) hits any interactive element in app list
  ## Returns the hit type and sets appIndex to the affected app
  let w = ui.image.width.float32
  let s = ui.scale
  let startY = 160.0 * s
  # Apple HIG: Row height for Body 13pt - 34pt total (13pt text + 10.5pt padding top/bottom)
  let itemHeight = 34.0 * s
  let expandedItemHeight = 22.0 * s
  let margin = 20.0 * s
  let containerWidth = w - margin * 2
  var currentY = startY + 8.0 * s

  for i, app in ui.apps:
    let rowY = currentY
    let rowCenterY = rowY + itemHeight / 2

    # Check arrow
    let canExpand = not app.task.isScanning and app.task.cache.len > 0
    if canExpand:
      let arrowX = margin + containerWidth - 28.0 * s
      let arrowY = rowCenterY - ui.iconSize.float32 / 2
      let arrowSize = ui.iconSize.float32
      if x >= arrowX and x <= arrowX + arrowSize and
         y >= arrowY and y <= arrowY + arrowSize:
        appIndex = i
        return htArrow

    # Check trash
    let canClean = not app.task.isScanning and app.task.cache.len > 0
    if canClean:
      let trashX = margin + containerWidth - 62.0 * s
      let trashY = rowCenterY - ui.iconSize.float32 / 2
      let trashSize = ui.iconSize.float32
      if x >= trashX and x <= trashX + trashSize and
         y >= trashY and y <= trashY + trashSize:
        appIndex = i
        return htTrash

    # Move to next row
    currentY += itemHeight
    if app.expanded and app.task.cache.len > 0:
      for _ in app.task.cache:
        currentY += expandedItemHeight

  result = htNone

proc handleMouseClick(ui: UI, x, y: float32) =
  # Check if About dialog is open and handle its clicks first
  if ui.aboutDialog == adsVisible:
    if ui.handleAboutDialogClick(x, y):
      return

  # Check app list interactions
  var appIndex: int
  let hit = ui.hitTestAppList(x, y, appIndex)
  case hit
  of htArrow:
    ui.apps[appIndex].expanded = not ui.apps[appIndex].expanded
    return
  of htTrash:
    ui.apps[appIndex].task.startCleanAsync()
    ui.apps[appIndex].status = "cleaning..."
    return
  of htNone:
    discard

  # Check main button
  let w = ui.image.width.float32
  let s = ui.scale
  let btnX = w / 2 - 90.0 * s
  let btnY = 92.0 * s
  let btnW = 180.0 * s
  let btnH = 40.0 * s

  if x >= btnX and x <= btnX + btnW and
     y >= btnY and y <= btnY + btnH:
    case ui.appState
    of asScan:
      if ui.onScan != nil:
        ui.onScan()
    of asClean:
      if ui.onClean != nil:
        ui.onClean()
    of asScanning:
      discard

proc updateIconHoverStates(ui: UI) =
  ## Update hover states for icons based on mouse position
  let x = ui.mouseX
  let y = ui.mouseY

  ui.hoverTrashIndex = -1
  ui.hoverArrowIndex = -1

  var appIndex: int
  let hit = ui.hitTestAppList(x, y, appIndex)
  case hit
  of htArrow:
    ui.hoverArrowIndex = appIndex
  of htTrash:
    ui.hoverTrashIndex = appIndex
  of htNone:
    discard

proc updateButtonState(ui: UI, isPressed: bool = false) =
  ## Update button state based on mouse position
  let w = ui.image.width.float32
  let s = ui.scale
  let btnX = w / 2 - 90.0 * s
  let btnY = 92.0 * s
  let btnW = 180.0 * s
  let btnH = 40.0 * s

  let x = ui.mouseX
  let y = ui.mouseY

  let isOverButton = x >= btnX and x <= btnX + btnW and
                     y >= btnY and y <= btnY + btnH
  
  # Also update icon hover states first
  ui.updateIconHoverStates()
  
  # Check if hovering over any interactive element (button, trash icon, or arrow)
  let isOverTrash = ui.hoverTrashIndex != -1
  let isOverArrow = ui.hoverArrowIndex != -1
  let isOverInteractive = isOverButton or isOverTrash or isOverArrow
  
  if isOverButton:
    if isPressed:
      ui.buttonState = bsPressed
    else:
      ui.buttonState = bsHover
  else:
    ui.buttonState = bsNormal
  
  # Change cursor based on hover state (only when state changes to avoid redundant calls)
  if isOverInteractive:
    if not ui.lastCursorWasHand:
      setSystemPointingHandCursor()
      ui.lastCursorWasHand = true
  else:
    if ui.lastCursorWasHand:
      setSystemArrowCursor()
      ui.lastCursorWasHand = false

proc setupCallbacks*(ui: UI) =
  ui.window.onMouseMove = proc() =
    let pos = ui.window.mousePos
    ui.mouseX = pos.x.float32
    ui.mouseY = pos.y.float32
    ui.updateButtonState(false)

  ui.window.onButtonPress = proc(button: Button) =
    if button == MouseLeft:
      ui.updateButtonState(true)
      let pos = ui.window.mousePos
      ui.handleMouseClick(pos.x.float32, pos.y.float32)

  ui.window.onButtonRelease = proc(button: Button) =
    if button == MouseLeft:
      ui.updateButtonState(false)

  ui.window.onResize = proc() =
    let size = ui.window.size
    ui.handleResize(size.x, size.y)

