import windy, pixie, chroma, std/[os, options, strutils, times]
import task, disk_info, filesize, scanner, config_loader, types, utils
import opengl

# Get current time in seconds for animations
proc getTimeSeconds(): float64 =
  return epochTime()

# Import SVG support from pixie
import pixie/fileformats/svg

# System cursor and menu support on macOS - using darwin library
when defined(macosx):
  import darwin/app_kit
  import darwin/foundation
  import darwin/objc/runtime
  
  var aboutCallback: proc() = nil
  
  proc showAboutDialogCallback(self: ID, cmd: SEL, sender: ID) {.cdecl.} =
    if aboutCallback != nil:
      aboutCallback()
  
  proc setupMacOSMenu*(appName: string, version: string, aboutCb: proc()) =
    aboutCallback = aboutCb
    
    # Get shared application
    let app = NSApplication.sharedApplication()
    
    # Create main menu
    let mainMenu = NSMenu.alloc().initWithTitle(NSString.withUTF8String("")).autorelease()
    
    # Create App menu
    let nilSel = cast[SEL](pointer(nil))
    let appMenuItem = NSMenuItem.alloc().initWithTitle(NSString.withUTF8String(appName), nilSel, NSString.withUTF8String("")).autorelease()
    
    # Create app submenu
    let appSubmenu = NSMenu.alloc().initWithTitle(NSString.withUTF8String(appName)).autorelease()
    
    # Add About menu item
    let aboutTitle = NSString.withUTF8String("About " & appName)
    let aboutAction = sel_registerName("showAboutDialogCallback:")
    let aboutItem = NSMenuItem.alloc().initWithTitle(aboutTitle, aboutAction, NSString.withUTF8String("")).autorelease()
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

  # Dark mode detection
  type
    NSAppearance* = ptr object of NSObject
    NSAppearanceName* = NSString

  proc currentAppearance*(self: NSApplication): NSAppearance {.objc: "effectiveAppearance".}
  proc name*(self: NSAppearance): NSAppearanceName {.objc: "name".}
  proc isEqualToString*(s1, s2: NSString): bool {.objc: "isEqualToString:".}

  proc isDarkMode*(): bool =
    let app = NSApplication.sharedApplication()
    let appearance = app.currentAppearance()
    if appearance.isNil:
      return false
    let name = appearance.name()
    # Check if appearance name contains "Dark"
    let nameStr = $name
    return nameStr.contains("Dark")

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

  ThemeColors* = object
    # Background colors
    background*: Color
    listBackground*: Color
    rowBackground*: Color
    rowBackgroundAlt*: Color
    dialogBackground*: Color
    buttonBackground*: Color
    buttonBackgroundHover*: Color
    buttonBackgroundPressed*: Color
    # Text colors
    textPrimary*: Color
    textSecondary*: Color
    textMuted*: Color
    textInverse*: Color
    # Border colors
    border*: Color
    separator*: Color
    # Accent colors
    accent*: Color
    accentHover*: Color
    accentPressed*: Color
    # Overlay
    overlay*: Color

proc getLightTheme*(): ThemeColors =
  result.background = color(1, 1, 1)
  result.listBackground = color(1, 1, 1)
  result.rowBackground = color(1, 1, 1, 0)
  result.rowBackgroundAlt = color(0.97, 0.97, 0.97, 0.5)
  result.dialogBackground = color(1, 1, 1)
  result.buttonBackground = color(0.95, 0.95, 0.97)
  result.buttonBackgroundHover = color(0.90, 0.90, 0.92)
  result.buttonBackgroundPressed = color(0.85, 0.85, 0.87)
  result.textPrimary = color(0.15, 0.15, 0.15)
  result.textSecondary = color(0.2, 0.2, 0.2)
  result.textMuted = color(0.5, 0.5, 0.5)
  result.textInverse = color(1, 1, 1)
  result.border = color(0.9, 0.9, 0.9)
  result.separator = color(0.93, 0.93, 0.93)
  result.accent = color(0.00, 0.48, 0.99)
  result.accentHover = color(0.10, 0.54, 1.00)
  result.accentPressed = color(0.00, 0.42, 0.90)
  result.overlay = color(0, 0, 0, 0.4)

proc getDarkTheme*(): ThemeColors =
  result.background = color(0.13, 0.13, 0.13)  # #212121
  result.listBackground = color(0.18, 0.18, 0.18)  # #2E2E2E
  result.rowBackground = color(0.18, 0.18, 0.18, 0)
  result.rowBackgroundAlt = color(0.22, 0.22, 0.22, 0.5)
  result.dialogBackground = color(0.22, 0.22, 0.22)  # #383838
  result.buttonBackground = color(0.28, 0.28, 0.28)
  result.buttonBackgroundHover = color(0.33, 0.33, 0.33)
  result.buttonBackgroundPressed = color(0.38, 0.38, 0.38)
  result.textPrimary = color(0.95, 0.95, 0.95)
  result.textSecondary = color(0.85, 0.85, 0.85)
  result.textMuted = color(0.55, 0.55, 0.55)
  result.textInverse = color(0.13, 0.13, 0.13)
  result.border = color(0.30, 0.30, 0.30)
  result.separator = color(0.25, 0.25, 0.25)
  result.accent = color(0.20, 0.60, 1.00)  # Brighter blue for dark mode
  result.accentHover = color(0.30, 0.65, 1.00)
  result.accentPressed = color(0.15, 0.55, 0.95)
  result.overlay = color(0, 0, 0, 0.6)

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
  except:
    echo "Failed to load SVG icon: ", path
    # Return a placeholder transparent image
    result = newImage(size, size)

proc loadSvgIconVariant(path: string, size: int, defaultColor, hoverColor: string): IconVariant =
  ## Load an SVG icon with default and hover colors
  result.default = loadSvgIcon(path, size, defaultColor)
  result.hover = loadSvgIcon(path, size, hoverColor)

proc newUI*(): UI =
  let window = newWindow("MacDevCleaner", ivec2(900, 700))
  
  let image = newImage(900, 700)
  let ctx = newContext(image)
  
  # Set default font - use SF Pro font
  ctx.font = "/Library/Fonts/SF-Pro.ttf"
  ctx.fontSize = 14
  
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
  when defined(macosx):
    let darkMode = isDarkMode()
  else:
    let darkMode = false
  
  # Load SVG icons with theme-appropriate colors
  let iconSize = 16
  let (defaultColor, hoverColor) = if darkMode:
      ("#A0A0A0", "#D0D0D0")  # Lighter gray for dark mode
    else:
      ("#808080", "#404040")  # Darker gray for light mode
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
    isDarkMode: darkMode
  )

proc initTasks*(ui: UI) =
  let configs = loadConfigFile(ConfigPath)

  for config in configs:
 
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
      if state.status == tsDone and state.taskType == ttScan:
        for i, app in ui.apps:
          if app.name == state.app:
            if state.total == 0:
              ui.apps[i].status = "No cache found"
            else:
              ui.apps[i].status = fileSizeHumanReadable(state.total)
            break
        ui.diskInfo = getDiskSpaceInfo()

    ui.apps.add(AppEntry(name: config.name, icon: config.icon, status: "", detected: true, task: task))

proc scanAll*(ui: UI) =
  ui.appState = asScanning
  ui.scanStartTime = getTimeSeconds()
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
      app.task.clean()
  ui.appState = asScan

proc drawBackground(ui: UI) =
  let ctx = ui.ctx
  let w = ui.image.width.float32
  let h = ui.image.height.float32
  
  ctx.fillStyle = ui.theme.background
  ctx.fillRect(0, 0, w, h)

proc drawDiskInfo(ui: UI) =
  let ctx = ui.ctx
  let info = ui.diskInfo.formatDiskInfo()
  
  # Draw title as part of disk info section
  ctx.fillStyle = ui.theme.textMuted
  ctx.fontSize = 12
  ctx.fillText("Storage", 30, 60)
  
  # Load and draw disk icon (scaled to 48x48)
  try:
    let icon = readImage("assets/icons/Disk-HD-Apple-icon.png")
    let scaledIcon = icon.resize(48, 48)
    ctx.drawImage(scaledIcon, 26, 86)
  except:
    # Fallback to circle if icon fails to load
    ctx.fillStyle = ui.theme.border
    ctx.fillCircle(circle(vec2(50, 110), 24))
  
  ctx.fillStyle = ui.theme.textSecondary
  ctx.fontSize = 14
  ctx.fillText("Total: " & info.total, 90, 100)
  ctx.fillText("Free: " & info.free, 90, 125)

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
  let startY = 160.0
  let itemHeight = 40.0
  let expandedItemHeight = 25.0
  let containerWidth = 860.0
  let cornerRadius = 10.0
  
  # macOS-style list background with theme-aware colors
  ctx.fillStyle = ui.theme.listBackground
  ctx.fillRoundedRect(rect(20.0, startY, containerWidth, 480.0), cornerRadius)
  
  # Add subtle border
  ctx.strokeStyle = ui.theme.border
  ctx.lineWidth = 1.0
  ctx.roundedRect(20.0, startY, containerWidth, 480.0, cornerRadius, cornerRadius, cornerRadius, cornerRadius)
  ctx.stroke()
  
  ctx.fontSize = 13
  var currentY = startY + 8.0
  
  # Calculate overall scan progress
  var scanningCount = 0
  var completedCount = 0
  for app in ui.apps:
    if app.task.isScanning:
      scanningCount += 1
    elif app.status.len > 0 and app.status != "scanning...":
      completedCount += 1
  
  for i, app in ui.apps:
    let y = currentY
    let rowY = y + 4
    let rowCenterY = y + itemHeight / 2  # Center of the row
    
    # Draw alternating row background for macOS-style
    if i mod 2 == 0:
      ctx.fillStyle = ui.theme.rowBackgroundAlt
      ctx.fillRect(22.0, rowY, containerWidth - 4, itemHeight - 8)
    
    # Draw arrow toggle (only show if scan is done and has cache items)
    # Icon is 16x16, so center it vertically: rowCenterY - 8
    let canExpand = not app.task.isScanning and app.task.cache.len > 0
    if canExpand:
      let isArrowHovered = ui.hoverArrowIndex == i
      drawArrow(ui, 20.0 + containerWidth - 24, rowCenterY - 8, app.expanded, isArrowHovered)
    
    # App name - vertically centered (fontSize 13, baseline offset ~10)
    ctx.fillStyle = ui.theme.textPrimary
    ctx.fillText(app.name, 35, rowCenterY + 4)
    
    # Status text - vertically centered (fontSize 11, baseline offset ~8)
    if app.status.len > 0:
      ctx.fillStyle = ui.theme.textMuted
      ctx.fontSize = 11
      ctx.fillText(app.status, 120, rowCenterY + 3)
      ctx.fontSize = 13
    
    # Draw spinner if scanning
    # Spinner is 16x16, center it vertically: rowCenterY - 8
    if app.task.isScanning:
      let spinnerProgress = (getTimeSeconds() - ui.scanStartTime).float32 mod 1.0
      drawSpinner(ui, 280.0, rowCenterY - 8, 16.0, spinnerProgress)
    
    # Draw trash icon for cleaning specific app (show when scan is done and has cache)
    # Icon is 16x16, center it vertically: rowCenterY - 8
    let canClean = not app.task.isScanning and app.task.cache.len > 0
    if canClean:
      let isTrashHovered = ui.hoverTrashIndex == i
      drawTrashIcon(ui, 20.0 + containerWidth - 54, rowCenterY - 8, isTrashHovered)
    
    # Move to next row position
    currentY += itemHeight
    
    # Draw expanded details if expanded
    if app.expanded and app.task.cache.len > 0:
      ctx.fontSize = 11
      for cacheItem in app.task.cache:
        ctx.fillStyle = ui.theme.textMuted
        # Show full path (no truncation with wide container)
        ctx.fillText(cacheItem.dir & " " & fileSizeHumanReadable(cacheItem.size), 45, currentY + 12)
        currentY += expandedItemHeight
      ctx.fontSize = 13
    
    # Draw subtle separator line - macOS style (very light)
    # Draw at the bottom of the current row content (currentY is already at the next row start)
    if i < ui.apps.len - 1:
      ctx.strokeStyle = ui.theme.separator
      ctx.lineWidth = 0.5
      ctx.strokeSegment(segment(vec2(35, currentY), vec2(20.0 + containerWidth - 15, currentY)))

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
  
  let btnX = w / 2 - 75
  let btnY = 92.0
  let btnW = 150.0
  let btnH = 32.0
  let cornerRadius = 6.0
  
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
  drawRoundedRect(ctx, btnX, btnY + 1, btnW, btnH, cornerRadius)
  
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
  
  # Draw subtle border
  ctx.strokeStyle = borderColor
  ctx.lineWidth = 0.5
  # Top edge highlight
  ctx.strokeSegment(segment(vec2(btnX + cornerRadius, btnY), vec2(btnX + btnW - cornerRadius, btnY)))
  
  # Draw text - macOS uses SF Pro Text, medium weight, centered
  ctx.fillStyle = textColor
  ctx.fontSize = 13

  let btnText = case ui.appState
    of asScan: "Scan"
    of asScanning: "Scanning..."
    of asClean: "Clean"
  
  # Center text horizontally and vertically using actual text metrics
  let textMetrics = ctx.measureText(btnText)
  let textWidth = textMetrics.width
  let textX = btnX + (btnW - textWidth) / 2
  let textY = btnY + 21  # Vertically centered in 32px button
  ctx.fillText(btnText, textX, textY)

proc drawGitHubLink(ui: UI) =
  let ctx = ui.ctx
  let w = ui.image.width.float32
  let h = ui.image.height.float32
  
  ctx.fillStyle = ui.theme.textMuted
  ctx.fontSize = 12
  ctx.fillText("github.com/bung87/MacDevCleaner", w - 250, h - 20)

proc drawAboutDialog(ui: UI) =
  if ui.aboutDialog == adsHidden:
    return
  
  let ctx = ui.ctx
  let w = ui.image.width.float32
  let h = ui.image.height.float32
  
  # Dialog dimensions
  let dialogW = 320.0
  let dialogH = 200.0
  let dialogX = (w - dialogW) / 2
  let dialogY = (h - dialogH) / 2
  let cornerRadius = 12.0
  
  # Draw semi-transparent overlay
  let alpha = ui.aboutDialogAnim * ui.theme.overlay.a
  ctx.fillStyle = color(ui.theme.overlay.r, ui.theme.overlay.g, ui.theme.overlay.b, alpha)
  ctx.fillRect(0, 0, w, h)
  
  # Draw dialog background with shadow
  let shadowOffset = 4.0 * ui.aboutDialogAnim
  ctx.fillStyle = color(0, 0, 0, 0.15 * ui.aboutDialogAnim)
  ctx.fillRoundedRect(rect(dialogX + shadowOffset, dialogY + shadowOffset, dialogW, dialogH), cornerRadius)
  
  # Draw dialog background
  ctx.fillStyle = ui.theme.dialogBackground
  ctx.fillRoundedRect(rect(dialogX, dialogY, dialogW, dialogH), cornerRadius)
  
  # Draw border
  ctx.strokeStyle = ui.theme.border
  ctx.lineWidth = 1.0
  ctx.roundedRect(dialogX, dialogY, dialogW, dialogH, cornerRadius, cornerRadius, cornerRadius, cornerRadius)
  ctx.stroke()
  
  # Draw app icon placeholder
  ctx.fillStyle = ui.theme.rowBackgroundAlt
  ctx.fillCircle(circle(vec2(dialogX + dialogW/2, dialogY + 55), 32))
  ctx.fillStyle = ui.theme.textPrimary
  ctx.fontSize = 24
  ctx.fillText("🧹", dialogX + dialogW/2 - 12, dialogY + 65)
  
  # Draw app name
  ctx.fillStyle = ui.theme.textPrimary
  ctx.fontSize = 16
  let appName = "MacDevCleaner"
  let nameMetrics = ctx.measureText(appName)
  ctx.fillText(appName, dialogX + (dialogW - nameMetrics.width) / 2, dialogY + 105)
  
  # Draw version
  ctx.fillStyle = ui.theme.textMuted
  ctx.fontSize = 12
  let versionText = "Version " & ui.appVersion
  let versionMetrics = ctx.measureText(versionText)
  ctx.fillText(versionText, dialogX + (dialogW - versionMetrics.width) / 2, dialogY + 125)
  
  # Draw copyright
  ctx.fillStyle = ui.theme.textMuted
  ctx.fontSize = 11
  let copyrightText = "© 2024 MacDevCleaner"
  let copyrightMetrics = ctx.measureText(copyrightText)
  ctx.fillText(copyrightText, dialogX + (dialogW - copyrightMetrics.width) / 2, dialogY + 150)
  
  # Draw OK button
  let btnW = 80.0
  let btnH = 24.0
  let btnX = dialogX + (dialogW - btnW) / 2
  let btnY = dialogY + dialogH - 40
  
  # Button background
  ctx.fillStyle = ui.theme.buttonBackground
  ctx.fillRoundedRect(rect(btnX, btnY, btnW, btnH), 6.0)
  ctx.strokeStyle = ui.theme.border
  ctx.lineWidth = 0.5
  ctx.roundedRect(btnX, btnY, btnW, btnH, 6.0, 6.0, 6.0, 6.0)
  ctx.stroke()
  
  # Button text
  ctx.fillStyle = ui.theme.textPrimary
  ctx.fontSize = 12
  let okText = "OK"
  let okMetrics = ctx.measureText(okText)
  ctx.fillText(okText, btnX + (btnW - okMetrics.width) / 2, btnY + 16)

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
  when defined(macosx):
    let currentDarkMode = isDarkMode()
    if currentDarkMode != ui.isDarkMode:
      ui.isDarkMode = currentDarkMode
      ui.theme = if currentDarkMode: getDarkTheme() else: getLightTheme()
      # Reload icons with theme-appropriate colors
      let iconSize = 16
      let (defaultColor, hoverColor) = if currentDarkMode:
          ("#A0A0A0", "#D0D0D0")
        else:
          ("#808080", "#404040")
      ui.icons = IconSet(
        trash: loadSvgIconVariant("assets/icons/trash.svg", iconSize, defaultColor, hoverColor),
        chevronDown: loadSvgIconVariant("assets/icons/chevron-down.svg", iconSize, defaultColor, hoverColor),
        chevronRight: loadSvgIconVariant("assets/icons/chevron-right.svg", iconSize, defaultColor, hoverColor)
      )

proc closeAboutDialog(ui: UI) =
  ui.aboutDialog = adsClosing

proc handleAboutDialogClick(ui: UI, x, y: float32): bool =
  if ui.aboutDialog != adsVisible:
    return false
  
  let w = ui.image.width.float32
  let h = ui.image.height.float32
  let dialogW = 320.0
  let dialogH = 200.0
  let dialogX = (w - dialogW) / 2
  let dialogY = (h - dialogH) / 2
  let btnW = 80.0
  let btnH = 24.0
  let btnX = dialogX + (dialogW - btnW) / 2
  let btnY = dialogY + dialogH - 40
  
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

proc draw*(ui: UI) =
  # Check for theme changes
  ui.updateTheme()
  
  # Poll for task progress updates
  ui.pollTaskProgress()
  
  # Update about dialog animation
  ui.updateAboutDialogAnimation()

  ui.drawBackground()
  ui.drawDiskInfo()
  ui.drawAppList()
  ui.drawMainButton()
  ui.drawGitHubLink()
  ui.drawAboutDialog()

  ui.renderGL()

proc handleMouseClick(ui: UI, x, y: float32) =
  # Check if About dialog is open and handle its clicks first
  if ui.aboutDialog == adsVisible:
    if ui.handleAboutDialogClick(x, y):
      return
  
  let w = ui.image.width.float32
  
  # Check for app list arrow clicks
  let startY = 160.0
  let itemHeight = 40.0
  let expandedItemHeight = 25.0
  let containerWidth = 860.0
  var currentY = startY + 10.0
  
  for i, app in ui.apps:
    let rowY = currentY
    let canExpand = not app.task.isScanning and app.task.cache.len > 0
    
    # Check if click is on the arrow area (right side of the row)
    if canExpand:
      let arrowX = 20.0 + containerWidth - 20
      let arrowY = rowY + 5
      let arrowSize = 8.0
      if x >= arrowX and x <= arrowX + arrowSize + 10 and
         y >= arrowY and y <= arrowY + arrowSize + 10:
        ui.apps[i].expanded = not ui.apps[i].expanded
        return
    
    # Check if click is on the trash icon
    let canClean = not app.task.isScanning and app.task.cache.len > 0
    if canClean:
      let trashX = 20.0 + containerWidth - 50
      let trashY = rowY + 2
      let trashW = 14.0f32
      let trashH = 16.0f32
      if x >= trashX and x <= trashX + trashW + 4 and
         y >= trashY - 3 and y <= trashY + trashH + 4:
        # Clean this specific app
        ui.apps[i].task.clean()
        ui.apps[i].status = "cleaned"
        ui.diskInfo = getDiskSpaceInfo()
        return
    
    # Move to next row position
    currentY += itemHeight
    
    # Account for expanded content in Y tracking
    if app.expanded and app.task.cache.len > 0:
      currentY += expandedItemHeight * app.task.cache.len.float32
  
  let btnX = w / 2 - 75
  let btnY = 92.0
  let btnW = 150.0
  let btnH = 32.0
  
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
  let startY = 160.0
  let itemHeight = 40.0
  let expandedItemHeight = 25.0
  let containerWidth = 860.0
  
  ui.hoverTrashIndex = -1
  ui.hoverArrowIndex = -1
  
  var currentY = startY + 10.0
  for i, app in ui.apps:
    let rowY = currentY
    
    # Check arrow hover
    let canExpand = not app.task.isScanning and app.task.cache.len > 0
    if canExpand:
      let arrowX = 20.0 + containerWidth - 20
      let arrowY = rowY + 5
      let arrowSize = 16.0
      if x >= arrowX and x <= arrowX + arrowSize and
         y >= arrowY and y <= arrowY + arrowSize:
        ui.hoverArrowIndex = i
    
    # Check trash icon hover
    let canClean = not app.task.isScanning and app.task.cache.len > 0
    if canClean:
      let trashX = 20.0 + containerWidth - 50
      let trashY = rowY + 2
      let trashSize = 16.0
      if x >= trashX and x <= trashX + trashSize and
         y >= trashY and y <= trashY + trashSize:
        ui.hoverTrashIndex = i
    
    # Move to next row
    currentY += itemHeight
    if app.expanded and app.task.cache.len > 0:
      currentY += expandedItemHeight * app.task.cache.len.float32

proc updateButtonState(ui: UI, isPressed: bool = false) =
  ## Update button state based on mouse position
  let w = ui.image.width.float32
  let btnX = w / 2 - 75
  let btnY = 92.0
  let btnW = 150.0
  let btnH = 32.0
  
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
  
  # Change cursor based on hover state
  when defined(macosx):
    if isOverInteractive:
      setSystemPointingHandCursor()
    else:
      setSystemArrowCursor()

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

proc shouldClose*(ui: UI): bool =
  return ui.window.closeRequested

proc pollEvents*() =
  windy.pollEvents()
