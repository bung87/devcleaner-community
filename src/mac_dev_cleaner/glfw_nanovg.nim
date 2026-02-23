import std/[sequtils, tables, os]
import glfw
import glfw/wrapper as glfwWrapper
import nanovg
import nanovg/wrapper as nvgWrapper
import pixie except Color
import ./fonts

export glfwWrapper
export Color

# GLFW native access for macOS (statically linked)
proc glfwGetCocoaWindow(window: pointer): pointer {.cdecl, importc.}

type
  GNVGPaint* = nanovg.Paint
  GNVGFontHandle* = cint
  GNVGImage* = ref object
    handle*: int
    width*: int
    height*: int

type GNVGWindow* = ref object
  glfwWindow*: glfw.Window
  vg*: nanovg.NVGContext
  width*, height*: int
  framebufferWidth*, framebufferHeight*: int
  pixelRatio*: float32
  mouseX*, mouseY*: float64
  mouseDown*: bool
  mousePressed*: bool
  mouseReleased*: bool
  wheelX*, wheelY*: float64
  keysPressed*: seq[int]
  keysReleased*: seq[int]
  keysDown*: seq[int]
  filesDropped*: bool
  droppedFiles*: seq[string]

proc mouseXScaled*(win: GNVGWindow): float32 =
  ## Get mouse X coordinate scaled for Retina displays
  return win.mouseX.float32 * win.pixelRatio

proc mouseYScaled*(win: GNVGWindow): float32 =
  ## Get mouse Y coordinate scaled for Retina displays
  return win.mouseY.float32 * win.pixelRatio

proc createWindow*(width, height: int, title: string, resizable: bool = true): GNVGWindow =
  result = GNVGWindow()
  result.width = width
  result.height = height

  # Initialize GLFW
  glfw.initialize()

  glfwWrapper.defaultWindowHints()
  glfwWrapper.windowHint(glfwWrapper.hClientApi.int32, glfwWrapper.oaOpenglApi.int32)
  glfwWrapper.windowHint(glfwWrapper.hContextVersionMajor.int32, 3'i32)
  glfwWrapper.windowHint(glfwWrapper.hContextVersionMinor.int32, 2'i32)
  glfwWrapper.windowHint(glfwWrapper.hOpenglProfile.int32, glfwWrapper.opCoreProfile.int32)
  glfwWrapper.windowHint(glfwWrapper.hOpenglForwardCompat.int32, 1'i32)
  glfwWrapper.windowHint(glfwWrapper.hResizable.int32, if resizable: 1 else: 0)

  let handle = glfwWrapper.createWindow(width.int32, height.int32, title.cstring, nil, nil)
  if handle == nil:
    raise newException(OSError, "Failed to create GLFW window")

  result.glfwWindow = newWindow(handle)

  glfwWrapper.makeContextCurrent(handle)
  glfwWrapper.swapInterval(1)

  nanovg.nvgInit(cast[pointer](glfwWrapper.getProcAddress))

  result.vg = nanovg.nvgCreateContext({nifAntialias, nifStencilStrokes})
  if result.vg == nil:
    raise newException(OSError, "Failed to create NanoVG context")

  discard loadFonts(result.vg)

  let (fbw, fbh) = result.glfwWindow.framebufferSize
  result.framebufferWidth = fbw.int
  result.framebufferHeight = fbh.int
  let (ww, wh) = result.glfwWindow.size
  result.pixelRatio = fbw.float32 / ww.float32

var gWindowTable*: Table[glfwWrapper.Window, GNVGWindow]

proc destroy*(win: GNVGWindow) =
  let handle = win.glfwWindow.getHandle()
  if handle in gWindowTable:
    gWindowTable.del(handle)

  if win.vg != nil:
    win.vg.nvgDeleteContext()
  win.glfwWindow.destroy()
  glfw.terminate()

proc shouldClose*(win: GNVGWindow): bool =
  win.glfwWindow.shouldClose

proc setShouldClose*(win: GNVGWindow, value: bool) =
  win.glfwWindow.shouldClose = value

proc setTitle*(win: GNVGWindow, title: string) =
  glfwWrapper.setWindowTitle(win.glfwWindow.getHandle(), title.cstring)

proc getNativeHandle*(win: GNVGWindow): pointer =
  ## Get the native window handle (NSWindow on macOS)
  result = glfwGetCocoaWindow(win.glfwWindow.getHandle())

proc swapBuffers*(win: GNVGWindow) =
  win.glfwWindow.swapBuffers()

proc getSize*(win: GNVGWindow): (int, int) =
  let s = win.glfwWindow.size
  result = (s.w.int, s.h.int)

proc getFramebufferSize*(win: GNVGWindow): (int, int) =
  let s = win.glfwWindow.framebufferSize
  result = (s.w.int, s.h.int)

proc updateSize*(win: GNVGWindow) =
  let (w, h) = win.getSize()
  win.width = w
  win.height = h
  let (fbw, fbh) = win.getFramebufferSize()
  win.framebufferWidth = fbw
  win.framebufferHeight = fbh
  win.pixelRatio = fbw.float32 / w.float32

proc getCursorPos*(win: GNVGWindow): (float64, float64) =
  let p = win.glfwWindow.cursorPos
  result = (p.x, p.y)

var cursorCache: Table[glfwWrapper.CursorShape, glfwWrapper.Cursor]

proc setCursor*(win: GNVGWindow, shape: glfwWrapper.CursorShape) =
  var cursor: glfwWrapper.Cursor
  if shape in cursorCache:
    cursor = cursorCache[shape]
  else:
    cursor = glfwWrapper.createStandardCursor(shape)
    if cursor != nil:
      cursorCache[shape] = cursor
  
  if cursor != nil:
    win.glfwWindow.cursor = cursor

proc isMouseButtonDown*(win: GNVGWindow, button: int): bool =
  let mb = case button
    of 0: mbLeft
    of 1: mbRight
    of 2: mbMiddle
    else: mbLeft
  win.glfwWindow.mouseButtonDown(mb)

proc isKeyDown*(win: GNVGWindow, key: int): bool =
  try:
    let k = Key(key)
    win.glfwWindow.isKeyDown(k)
  except CatchableError:
    false

proc getAndClearScrollDelta*(win: GNVGWindow, pixelRatio: float32): (float32, float32) =
  let rawDeltaX = win.wheelX
  let rawDeltaY = win.wheelY
  win.wheelX = 0
  win.wheelY = 0
  result = (rawDeltaX.float32 * 3.0, rawDeltaY.float32 * 3.0)

proc createFont*(win: GNVGWindow, name, path: string): int =
  let fontId = win.vg.createFont(name, path)
  if fontId == NoFont:
    return -1
  return fontId.int

proc fontSize*(win: GNVGWindow, size: float32) =
  win.vg.fontSize(size)

proc fontFace*(win: GNVGWindow, font: string) =
  win.vg.fontFace(font)

proc textAlign*(win: GNVGWindow, alignBits: int) =
  var ha: HorizontalAlign = haLeft
  var va: VerticalAlign = vaBaseline
  
  if (alignBits and 2) != 0: ha = haCenter
  elif (alignBits and 4) != 0: ha = haRight
  
  if (alignBits and 8) != 0: va = vaTop
  elif (alignBits and 16) != 0: va = vaMiddle
  elif (alignBits and 32) != 0: va = vaBottom
  elif (alignBits and 64) != 0: va = vaBaseline
  
  win.vg.textAlign(ha, va)

proc text*(win: GNVGWindow, x, y: float32, text: string): float32 =
  win.vg.text(x, y, text)

proc textBounds*(win: GNVGWindow, x, y: float32, text: string): (float32, float32, float32, float32) =
  let (bounds, _) = win.vg.textBounds(x, y, text)
  result = (bounds.x1.float32, bounds.y1.float32, bounds.x2.float32, bounds.y2.float32)

proc measureText*(win: GNVGWindow, text: string, fontSize: float32, font: InterFont): float32 =
  win.vg.fontSize(fontSize)
  win.vg.fontFace(InterFontNames[font])
  let (bounds, _) = win.vg.textBounds(0, 0, text)
  return bounds.x2.float32 - bounds.x1.float32

proc beginFrame*(win: GNVGWindow) =
  win.vg.beginFrame(win.framebufferWidth.float32, win.framebufferHeight.float32, win.pixelRatio)

proc beginFrameLogical*(win: GNVGWindow) =
  win.vg.beginFrame(win.width.float32, win.height.float32, 1.0)

proc endFrame*(win: GNVGWindow) =
  win.vg.endFrame()

proc save*(win: GNVGWindow) =
  win.vg.save()

proc restore*(win: GNVGWindow) =
  win.vg.restore()

proc reset*(win: GNVGWindow) =
  win.vg.reset()

proc strokeColor*(win: GNVGWindow, color: nvgWrapper.Color) =
  win.vg.strokeColor(color)

proc fillColor*(win: GNVGWindow, color: nvgWrapper.Color) =
  win.vg.fillColor(color)

proc strokeWidth*(win: GNVGWindow, width: float32) =
  win.vg.strokeWidth(width)

proc lineCap*(win: GNVGWindow, cap: int) =
  let lc = case cap
    of 0: lcjButt
    of 1: lcjRound
    of 2: lcjSquare
    else: lcjButt
  win.vg.lineCap(lc)

proc lineJoin*(win: GNVGWindow, join: int) =
  let lj = case join
    of 0: lcjRound
    of 1: lcjBevel
    of 2: lcjMiter
    else: lcjRound
  win.vg.lineJoin(lj)

proc beginPath*(win: GNVGWindow) =
  win.vg.beginPath()

proc moveTo*(win: GNVGWindow, x, y: float32) =
  win.vg.moveTo(x, y)

proc lineTo*(win: GNVGWindow, x, y: float32) =
  win.vg.lineTo(x, y)

proc rect*(win: GNVGWindow, x, y, w, h: float32) =
  win.vg.rect(x, y, w, h)

proc roundedRect*(win: GNVGWindow, x, y, w, h, r: float32) =
  win.vg.roundedRect(x, y, w, h, r)

proc circle*(win: GNVGWindow, cx, cy, r: float32) =
  win.vg.circle(cx, cy, r)

proc arc*(win: GNVGWindow, cx, cy, r, a0, a1: float32, dir: int) =
  let w = if dir == 1: pwCCW else: pwCW
  win.vg.arc(cx, cy, r, a0, a1, w)

proc closePath*(win: GNVGWindow) =
  win.vg.closePath()

proc fill*(win: GNVGWindow) =
  win.vg.fill()

proc stroke*(win: GNVGWindow) =
  win.vg.stroke()

proc drawRect*(win: GNVGWindow, x, y, w, h: float32, color: Color) =
  win.vg.beginPath()
  win.vg.rect(x, y, w, h)
  win.vg.fillColor(color)
  win.vg.fill()

proc drawRoundedRect*(win: GNVGWindow, x, y, w, h, r: float32, color: Color) =
  win.vg.beginPath()
  win.vg.roundedRect(x, y, w, h, r)
  win.vg.fillColor(color)
  win.vg.fill()

proc drawRoundedRectGradient*(win: GNVGWindow, x, y, w, h, r: float32, colorTop, colorBottom: Color) =
  ## Draw a rounded rectangle with vertical gradient fill
  win.vg.beginPath()
  win.vg.roundedRect(x, y, w, h, r)
  let paint = win.vg.linearGradient(x, y, x, y + h, colorTop, colorBottom)
  win.vg.fillPaint(paint)
  win.vg.fill()

proc drawRoundedRectVarying*(win: GNVGWindow, x, y, w, h: float32,
                             radTopLeft, radTopRight, radBottomRight, radBottomLeft: float32,
                             color: Color) =
  win.vg.beginPath()
  win.vg.roundedRect(x, y, w, h, radTopLeft, radTopRight, radBottomRight, radBottomLeft)
  win.vg.fillColor(color)
  win.vg.fill()

proc drawRoundedRectStroke*(win: GNVGWindow, x, y, w, h, r, strokeWidth: float32, color: Color) =
  win.vg.beginPath()
  win.vg.roundedRect(x, y, w, h, r)
  win.vg.strokeColor(color)
  win.vg.strokeWidth(strokeWidth)
  win.vg.stroke()

proc drawRoundedRectVaryingStroke*(win: GNVGWindow, x, y, w, h: float32,
                                   radTopLeft, radTopRight, radBottomRight, radBottomLeft: float32,
                                   strokeWidth: float32, color: Color) =
  win.vg.beginPath()
  win.vg.roundedRect(x, y, w, h, radTopLeft, radTopRight, radBottomRight, radBottomLeft)
  win.vg.strokeColor(color)
  win.vg.strokeWidth(strokeWidth)
  win.vg.stroke()

proc drawCircle*(win: GNVGWindow, cx, cy, r: float32, color: Color) =
  win.vg.beginPath()
  win.vg.circle(cx, cy, r)
  win.vg.fillColor(color)
  win.vg.fill()

proc drawLine*(win: GNVGWindow, x1, y1, x2, y2, width: float32, color: Color) =
  win.vg.beginPath()
  win.vg.moveTo(x1, y1)
  win.vg.lineTo(x2, y2)
  win.vg.strokeColor(color)
  win.vg.strokeWidth(width)
  win.vg.stroke()

proc drawText*(win: GNVGWindow, x, y: float32, text: string, fontSize: float32, font: InterFont, color: Color, alignCenter: bool = false) =
  win.vg.fontSize(fontSize)
  win.vg.fontFace(InterFontNames[font])
  win.vg.fillColor(color)
  if alignCenter:
    win.vg.textAlign(haCenter, vaMiddle)
  else:
    win.vg.textAlign(haLeft, vaMiddle)
  discard win.vg.text(x, y, text)

proc scissor*(win: GNVGWindow, x, y, w, h: float32) =
  win.vg.scissor(x, y, w, h)

proc resetScissor*(win: GNVGWindow) =
  win.vg.resetScissor()

proc createImageFromRGBA*(win: GNVGWindow, width, height: int, data: seq[uint8]): GNVGImage =
  result = nil
  if data.len < width * height * 4:
    return nil
  
  var dataCopy = data
  let handle = win.vg.createImageRGBA(width, height, {}, dataCopy)
  if handle == nvgWrapper.Image(0):
    return nil
  
  result = GNVGImage(handle: handle.cint, width: width, height: height)

proc loadImage*(win: GNVGWindow, path: string): GNVGImage =
  ## Load an image from file (PNG, JPG, etc.)
  result = nil
  if not fileExists(path):
    return nil
  
  try:
    let img = pixie.readImage(path)
    let width = img.width
    let height = img.height
    
    # Convert to RGBA data - pixie stores as RGBX (4 bytes per pixel)
    var data = newSeq[uint8](width * height * 4)
    for y in 0..<height:
      for x in 0..<width:
        let color = img[x, y]  # Returns ColorRGBX
        let idx = (y * width + x) * 4
        data[idx] = color.r
        data[idx + 1] = color.g
        data[idx + 2] = color.b
        data[idx + 3] = color.a
    
    result = win.createImageFromRGBA(width, height, data)
  except:
    result = nil

proc drawImage*(win: GNVGWindow, img: GNVGImage, x, y, w, h: float32) =
  if img.isNil or img.handle == 0:
    return
  
  let paint = win.vg.imagePattern(x, y, w, h, 0.0, nvgWrapper.Image(img.handle), 1.0)
  win.vg.beginPath()
  win.vg.rect(x, y, w, h)
  win.vg.fillPaint(paint)
  win.vg.fill()

proc deleteImage*(win: GNVGWindow, img: GNVGImage) =
  if not img.isNil and img.handle != 0:
    win.vg.deleteImage(nvgWrapper.Image(img.handle))
    img.handle = 0

proc resetTransform*(win: GNVGWindow) =
  win.vg.resetTransform()

proc translate*(win: GNVGWindow, x, y: float32) =
  win.vg.translate(x, y)

proc scale*(win: GNVGWindow, x, y: float32) =
  win.vg.scale(x, y)

proc globalScrollCb(handle: glfwWrapper.Window, xOffset, yOffset: cdouble) {.cdecl.} =
  if handle in gWindowTable:
    let win = gWindowTable[handle]
    win.wheelX += xOffset
    win.wheelY += yOffset

proc globalMouseButtonCb(handle: glfwWrapper.Window, button, pressed, modKeys: int32) {.cdecl.} =
  if handle in gWindowTable:
    let win = gWindowTable[handle]
    if pressed.bool:
      win.mouseDown = true
      win.mousePressed = true
    else:
      win.mouseDown = false
      win.mouseReleased = true

proc globalCursorPosCb(handle: glfwWrapper.Window, x, y: cdouble) {.cdecl.} =
  if handle in gWindowTable:
    let win = gWindowTable[handle]
    win.mouseX = x.float64
    win.mouseY = y.float64

proc globalKeyCb(handle: glfwWrapper.Window, key, scanCode, action, modKeys: int32) {.cdecl.} =
  if handle in gWindowTable:
    let win = gWindowTable[handle]
    if action == 1:
      win.keysPressed.add(key.int)
      if key.int notin win.keysDown:
        win.keysDown.add(key.int)
    elif action == 0:
      win.keysReleased.add(key.int)
      win.keysDown.keepItIf(it != key.int)

proc globalDropCb(handle: glfwWrapper.Window, count: int32, paths: cstringArray) {.cdecl.} =
  if handle in gWindowTable:
    let win = gWindowTable[handle]
    win.droppedFiles = newSeq[string](count.int)
    for i in 0..<count.int:
      win.droppedFiles[i] = $paths[i]
    win.filesDropped = true

proc globalFramebufferSizeCb(handle: glfwWrapper.Window, width, height: int32) {.cdecl.} =
  if handle in gWindowTable:
    let win = gWindowTable[handle]
    win.framebufferWidth = width.int
    win.framebufferHeight = height.int
    let (ww, wh) = win.getSize()
    win.width = ww
    win.height = wh
    if ww > 0:
      win.pixelRatio = width.float32 / ww.float32

proc setupCallbacks*(win: GNVGWindow) =
  let handle = win.glfwWindow.getHandle()
  gWindowTable[handle] = win
  discard glfwWrapper.setScrollCallback(handle, globalScrollCb)
  discard glfwWrapper.setMouseButtonCallback(handle, globalMouseButtonCb)
  discard glfwWrapper.setCursorPosCallback(handle, globalCursorPosCb)
  discard glfwWrapper.setKeyCallback(handle, globalKeyCb)
  discard glfwWrapper.setDropCallback(handle, globalDropCb)
  discard glfwWrapper.setFramebufferSizeCallback(handle, globalFramebufferSizeCb)

proc clearInputState*(win: GNVGWindow) =
  win.mousePressed = false
  win.mouseReleased = false
  win.keysPressed.setLen(0)
  win.keysReleased.setLen(0)
  win.filesDropped = false
  win.droppedFiles.setLen(0)

proc getTime*(): float64 =
  glfw.getTime()
