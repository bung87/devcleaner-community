import windy, pixie, chroma, std/os
import task, disk_info, filesize
import apps/[mac, ios, nodejs, python, ruby]
import opengl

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

  ButtonState = enum
    bsNormal
    bsHover
    bsPressed

type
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
    mouseY: 0
  )

proc initTasks*(ui: UI) =
  var macTask = newMacTask()
  macTask.onTaskData = proc(data: TaskData) =
    for i, app in ui.apps:
      if app.name == "Mac":
        ui.apps[i].status = data.info
        break
  macTask.onTaskState = proc(state: TaskState) =
    if state.status == tsDone and state.taskType == ttScan:
      for i, app in ui.apps:
        if app.name == "Mac":
          if state.total == 0:
            ui.apps[i].status = "empty"
          else:
            ui.apps[i].status = fileSizeHumanReadable(state.total)
          break
      ui.diskInfo = getDiskSpaceInfo()
  ui.apps.add(AppEntry(name: "Mac", status: "", detected: true, task: macTask))

  let xcodeDir = expandTilde("~/Library/Developer/Xcode/")
  let simulatorDir = expandTilde("~/Library/Application Support/iPhone Simulator/")
  if dirExists(xcodeDir) or dirExists(simulatorDir):
    var iosTask = newIosTask()
    iosTask.onTaskData = proc(data: TaskData) =
      for i, app in ui.apps:
        if app.name == "iOS":
          ui.apps[i].status = data.info
          break
    iosTask.onTaskState = proc(state: TaskState) =
      if state.status == tsDone and state.taskType == ttScan:
        for i, app in ui.apps:
          if app.name == "iOS":
            if state.total == 0:
              ui.apps[i].status = "empty"
            else:
              ui.apps[i].status = fileSizeHumanReadable(state.total)
            break
    ui.apps.add(AppEntry(name: "iOS", status: "detected", detected: true, task: iosTask))

  if findExe("node") != "":
    var nodeTask = newNodeTask()
    nodeTask.onTaskData = proc(data: TaskData) =
      for i, app in ui.apps:
        if app.name == "Node.js":
          ui.apps[i].status = data.info
          break
    nodeTask.onTaskState = proc(state: TaskState) =
      if state.status == tsDone and state.taskType == ttScan:
        for i, app in ui.apps:
          if app.name == "Node.js":
            if state.total == 0:
              ui.apps[i].status = "empty"
            else:
              ui.apps[i].status = fileSizeHumanReadable(state.total)
            break
    ui.apps.add(AppEntry(name: "Node.js", status: "installed", detected: true, task: nodeTask))

  if findExe("python3") != "":
    var pyTask = newPythonTask()
    pyTask.onTaskData = proc(data: TaskData) =
      for i, app in ui.apps:
        if app.name == "Python":
          ui.apps[i].status = data.info
          break
    pyTask.onTaskState = proc(state: TaskState) =
      if state.status == tsDone and state.taskType == ttScan:
        for i, app in ui.apps:
          if app.name == "Python":
            if state.total == 0:
              ui.apps[i].status = "empty"
            else:
              ui.apps[i].status = fileSizeHumanReadable(state.total)
            break
    ui.apps.add(AppEntry(name: "Python", status: "installed", detected: true, task: pyTask))

  if findExe("ruby") != "":
    var rubyTask = newRubyTask()
    rubyTask.onTaskData = proc(data: TaskData) =
      for i, app in ui.apps:
        if app.name == "Ruby":
          ui.apps[i].status = data.info
          break
    rubyTask.onTaskState = proc(state: TaskState) =
      if state.status == tsDone and state.taskType == ttScan:
        for i, app in ui.apps:
          if app.name == "Ruby":
            if state.total == 0:
              ui.apps[i].status = "empty"
            else:
              ui.apps[i].status = fileSizeHumanReadable(state.total)
            break
    ui.apps.add(AppEntry(name: "Ruby", status: "installed", detected: true, task: rubyTask))

proc scanAll*(ui: UI) =
  ui.appState = asScanning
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
  
  ctx.fillStyle = color(1, 1, 1)
  ctx.fillRect(0, 0, w, h)

proc drawTitle(ui: UI) =
  let ctx = ui.ctx
  ctx.fillStyle = color(0.2, 0.2, 0.2)
  ctx.fontSize = 30
  ctx.fillText("MacDevCleaner", 20, 40)

proc drawDiskInfo(ui: UI) =
  let ctx = ui.ctx
  let info = ui.diskInfo.formatDiskInfo()
  
  # Load and draw disk icon (scaled to 48x48)
  try:
    let icon = readImage("assets/icons/Disk-HD-Apple-icon.png")
    let scaledIcon = icon.resize(48, 48)
    ctx.drawImage(scaledIcon, 26, 86)
  except:
    # Fallback to circle if icon fails to load
    ctx.fillStyle = color(0.8, 0.8, 0.8)
    ctx.fillCircle(circle(vec2(50, 110), 24))
  
  ctx.fillStyle = color(0.2, 0.2, 0.2)
  ctx.fontSize = 14
  ctx.fillText("Total: " & info.total, 90, 100)
  ctx.fillText("Free: " & info.free, 90, 125)

proc drawArrow(ctx: Context, x, y: float32, expanded: bool) =
  ## Draw a macOS-style disclosure triangle (chevron)
  ctx.strokeStyle = color(0.5, 0.5, 0.5)
  ctx.lineWidth = 1.5
  let size = 6.0f32
  
  if expanded:
    # Draw chevron pointing up (expanded state)
    ctx.strokeSegment(segment(vec2(x, y + size), vec2(x + size, y)))
    ctx.strokeSegment(segment(vec2(x + size, y), vec2(x + size * 2, y + size)))
  else:
    # Draw chevron pointing down (collapsed state)
    ctx.strokeSegment(segment(vec2(x, y), vec2(x + size, y + size)))
    ctx.strokeSegment(segment(vec2(x + size, y + size), vec2(x + size * 2, y)))

proc drawTrashIcon(ctx: Context, x, y: float32) =
  ## Draw a macOS-style trash can icon (SF Symbols style)
  ctx.strokeStyle = color(0.5, 0.5, 0.5)
  ctx.lineWidth = 1.2
  
  let w = 16.0f32
  let h = 18.0f32
  
  # Draw lid (slightly curved top)
  ctx.strokeSegment(segment(vec2(x + 2, y + 2), vec2(x + w - 2, y + 2)))
  # Lid handle (small rectangle on top)
  ctx.strokeSegment(segment(vec2(x + w/2 - 3, y), vec2(x + w/2 + 3, y)))
  ctx.strokeSegment(segment(vec2(x + w/2 - 3, y), vec2(x + w/2 - 3, y + 2)))
  ctx.strokeSegment(segment(vec2(x + w/2 + 3, y), vec2(x + w/2 + 3, y + 2)))
  
  # Draw body (rounded rectangle shape using lines)
  # Left side
  ctx.strokeSegment(segment(vec2(x + 2, y + 4), vec2(x + 2, y + h - 2)))
  # Right side  
  ctx.strokeSegment(segment(vec2(x + w - 2, y + 4), vec2(x + w - 2, y + h - 2)))
  # Bottom (slightly curved)
  ctx.strokeSegment(segment(vec2(x + 2, y + h - 2), vec2(x + w - 2, y + h - 2)))
  
  # Draw vertical lines inside (three lines like SF Symbols trash)
  ctx.strokeStyle = color(0.6, 0.6, 0.6)
  ctx.lineWidth = 1.0
  let lineStart = y + 7
  let lineEnd = y + h - 4
  ctx.strokeSegment(segment(vec2(x + w/4 + 1, lineStart), vec2(x + w/4 + 1, lineEnd)))
  ctx.strokeSegment(segment(vec2(x + w/2, lineStart), vec2(x + w/2, lineEnd)))
  ctx.strokeSegment(segment(vec2(x + w*3/4 - 1, lineStart), vec2(x + w*3/4 - 1, lineEnd)))

proc drawAppList(ui: UI) =
  let ctx = ui.ctx
  let startY = 160.0
  let itemHeight = 40.0
  let expandedItemHeight = 25.0
  let containerWidth = 860.0
  
  ctx.fillStyle = color(0.95, 0.95, 0.95)
  ctx.fillRect(20.0, startY, containerWidth, 480.0)
  
  ctx.fontSize = 14
  var currentY = startY + 10.0
  
  for i, app in ui.apps:
    let y = currentY
    
    # Draw arrow toggle (only show if scan is done and has cache items)
    let canExpand = not app.task.isScanning and app.task.cache.len > 0
    if canExpand:
      drawArrow(ctx, 20.0 + containerWidth - 20, y + 5, app.expanded)
    
    ctx.fillStyle = color(0.2, 0.2, 0.2)
    ctx.fillText(app.name, 35, y + 15)
    
    if app.status.len > 0:
      ctx.fillStyle = color(0.5, 0.5, 0.5)
      ctx.fillText(app.status, 120, y + 15)
    
    # Draw trash icon for cleaning specific app (show when scan is done and has cache)
    let canClean = not app.task.isScanning and app.task.cache.len > 0
    if canClean:
      drawTrashIcon(ctx, 20.0 + containerWidth - 50, y + 2)
    
    # Move to next row position
    currentY += itemHeight
    
    # Draw expanded details if expanded
    if app.expanded and app.task.cache.len > 0:
      ctx.fontSize = 11
      for cacheItem in app.task.cache:
        ctx.fillStyle = color(0.4, 0.4, 0.4)
        # Show full path (no truncation with wide container)
        ctx.fillText(cacheItem.dir & " " & fileSizeHumanReadable(cacheItem.size), 45, currentY + 12)
        currentY += expandedItemHeight
      ctx.fontSize = 14
    
    # Draw separator line
    if i < ui.apps.len - 1:
      ctx.strokeStyle = color(0.85, 0.85, 0.85)
      ctx.strokeSegment(segment(vec2(30, currentY - 10), vec2(20.0 + containerWidth - 10, currentY - 10)))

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
  
  let btnX = w / 2 - 80
  let btnY = 90.0
  let btnW = 160.0
  let btnH = 50.0
  let cornerRadius = 10.0
  
  # Determine button colors based on state
  var baseColor: Color
  var shadowColor: Color
  var textY: float32
  
  case ui.buttonState
  of bsNormal:
    baseColor = color(0.25, 0.65, 0.85)
    shadowColor = color(0.15, 0.45, 0.65)
    textY = btnY + 30
  of bsHover:
    baseColor = color(0.30, 0.70, 0.90)
    shadowColor = color(0.20, 0.50, 0.70)
    textY = btnY + 30
  of bsPressed:
    baseColor = color(0.20, 0.55, 0.75)
    shadowColor = color(0.10, 0.40, 0.60)
    textY = btnY + 32  # Text moves down slightly when pressed
  
  # Draw shadow (3D effect)
  ctx.fillStyle = shadowColor
  drawRoundedRect(ctx, btnX, btnY + 4, btnW, btnH, cornerRadius)
  
  # Draw button body
  ctx.fillStyle = baseColor
  drawRoundedRect(ctx, btnX, btnY, btnW, btnH, cornerRadius)
  
  # Draw highlight at top (3D effect)
  ctx.fillStyle = color(0.45, 0.80, 0.95)
  let highlightH = 3.0
  ctx.fillRect(btnX + cornerRadius, btnY, btnW - cornerRadius * 2, highlightH)
  ctx.fillCircle(circle(vec2(btnX + cornerRadius, btnY + highlightH / 2), highlightH / 2))
  ctx.fillCircle(circle(vec2(btnX + btnW - cornerRadius, btnY + highlightH / 2), highlightH / 2))
  
  # Draw text
  ctx.fillStyle = color(1, 1, 1)
  ctx.fontSize = 18
  let btnText = case ui.appState
    of asScan: "Scan"
    of asScanning: "Scanning..."
    of asClean: "Clean"
  
  # Center text
  let textWidth = 80.0  # Approximate text width
  ctx.fillText(btnText, btnX + (btnW - textWidth) / 2, textY)

proc drawGitHubLink(ui: UI) =
  let ctx = ui.ctx
  let w = ui.image.width.float32
  let h = ui.image.height.float32
  
  ctx.fillStyle = color(0.4, 0.4, 0.4)
  ctx.fontSize = 12
  ctx.fillText("github.com/bung87/MacDevCleaner", w - 250, h - 20)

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
  # Poll for task progress updates
  ui.pollTaskProgress()

  ui.drawBackground()
  ui.drawTitle()
  ui.drawDiskInfo()
  ui.drawAppList()
  ui.drawMainButton()
  ui.drawGitHubLink()

  ui.renderGL()

proc handleMouseClick(ui: UI, x, y: float32) =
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
  
  let btnX = w / 2 - 80
  let btnY = 90.0
  let btnW = 160.0
  let btnH = 50.0
  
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

proc updateButtonState(ui: UI, isPressed: bool = false) =
  ## Update button state based on mouse position
  let w = ui.image.width.float32
  let btnX = w / 2 - 80
  let btnY = 90.0
  let btnW = 160.0
  let btnH = 50.0
  
  let x = ui.mouseX
  let y = ui.mouseY
  
  let isOverButton = x >= btnX and x <= btnX + btnW and
                     y >= btnY and y <= btnY + btnH
  
  if isOverButton:
    if isPressed:
      ui.buttonState = bsPressed
    else:
      ui.buttonState = bsHover
  else:
    ui.buttonState = bsNormal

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
