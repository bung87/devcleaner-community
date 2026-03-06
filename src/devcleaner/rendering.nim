## Rendering Module
## Provides convenient drawing primitives and text rendering using NanoVG
## Adapted from bookmarkey/src/bookmarkey/rendering.nim

import std/unicode
import nanovg
import fonts
import emoji_renderer

export nanovg.Color, nanovg.Font, nanovg.NoFont
export emoji_renderer.isEmoji, emoji_renderer.drawEmoji, emoji_renderer.measureEmoji, emoji_renderer.clearEmojiCache

# Basic shape drawing procs
proc drawRect*(vg: NVGContext, x, y, w, h: float32, color: Color) =
  vg.beginPath()
  vg.rect(x, y, w, h)
  vg.fillColor(color)
  vg.fill()

proc drawRoundedRect*(vg: NVGContext, x, y, w, h, r: float32, color: Color) =
  vg.beginPath()
  vg.roundedRect(x, y, w, h, r)
  vg.fillColor(color)
  vg.fill()

proc drawRoundedRectGradient*(vg: NVGContext, x, y, w, h, r: float32, colorTop, colorBottom: Color) =
  ## Draw a rounded rectangle with vertical gradient fill
  vg.beginPath()
  vg.roundedRect(x, y, w, h, r)
  let paint = vg.linearGradient(x, y, x, y + h, colorTop, colorBottom)
  vg.fillPaint(paint)
  vg.fill()

proc drawRoundedRectVarying*(vg: NVGContext, x, y, w, h: float32,
                             radTopLeft, radTopRight, radBottomRight, radBottomLeft: float32,
                             color: Color) =
  vg.beginPath()
  vg.roundedRect(x, y, w, h, radTopLeft, radTopRight, radBottomRight, radBottomLeft)
  vg.fillColor(color)
  vg.fill()

proc drawRoundedRectStroke*(vg: NVGContext, x, y, w, h, r, strokeWidth: float32, color: Color) =
  vg.beginPath()
  vg.roundedRect(x, y, w, h, r)
  vg.strokeColor(color)
  vg.strokeWidth(strokeWidth)
  vg.stroke()

proc drawRoundedRectVaryingStroke*(vg: NVGContext, x, y, w, h: float32,
                                   radTopLeft, radTopRight, radBottomRight, radBottomLeft: float32,
                                   strokeWidth: float32, color: Color) =
  vg.beginPath()
  vg.roundedRect(x, y, w, h, radTopLeft, radTopRight, radBottomRight, radBottomLeft)
  vg.strokeColor(color)
  vg.strokeWidth(strokeWidth)
  vg.stroke()

proc drawCircle*(vg: NVGContext, cx, cy, r: float32, color: Color) =
  vg.beginPath()
  vg.circle(cx, cy, r)
  vg.fillColor(color)
  vg.fill()

proc drawLine*(vg: NVGContext, x1, y1, x2, y2, width: float32, color: Color) =
  vg.beginPath()
  vg.moveTo(x1, y1)
  vg.lineTo(x2, y2)
  vg.strokeColor(color)
  vg.strokeWidth(width)
  vg.stroke()

# Text drawing procs
proc drawText*(vg: NVGContext, x, y: float32, text: string, fontSize: float32, color: Color, font: Font = NoFont) =
  ## Draw text with specified font (left-aligned, vertically centered)
  ## If font is NoFont, uses the default font from fonts module
  vg.fontSize(fontSize)
  let actualFont = if font != NoFont: font else: getDefaultFont()
  if actualFont != NoFont:
    vg.fontFace(actualFont)
  vg.textAlign(haLeft, vaMiddle)
  vg.fillColor(color)
  discard vg.text(x, y, text)
  vg.textAlign(haLeft, vaBaseline)


proc drawTextCentered*(vg: NVGContext, x, y: float32, text: string, fontSize: float32, color: Color, font: Font = NoFont) =
  ## Draw centered text with specified font
  ## If font is NoFont, uses the default font from fonts module
  vg.fontSize(fontSize)
  let actualFont = if font != NoFont: font else: getDefaultFont()
  if actualFont != NoFont:
    vg.fontFace(actualFont)
  vg.textAlign(haCenter, vaMiddle)
  vg.fillColor(color)
  discard vg.text(x, y, text)
  vg.textAlign(haLeft, vaBaseline)

proc measureText*(vg: NVGContext, text: string, fontSize: float32, font: Font = NoFont): float32 =
  ## Measure text width at given font size with specified font
  ## If font is NoFont, uses the default font from fonts module
  vg.fontSize(fontSize)
  let actualFont = if font != NoFont: font else: getDefaultFont()
  if actualFont != NoFont:
    vg.fontFace(actualFont)
  let (bounds, _) = vg.textBounds(0, 0, text)
  return bounds.x2.float32 - bounds.x1.float32

proc truncateText*(vg: NVGContext, text: string, fontSize: float32, font: Font, maxWidth: float32): string =
  ## Truncate text with ellipsis if it exceeds maxWidth
  result = text
  let textWidth = measureText(vg, text, fontSize, font)
  if textWidth <= maxWidth:
    return result
  
  # Binary search for the best truncation point
  var low = 0
  var high = text.len
  while low < high:
    let mid = (low + high + 1) div 2
    let truncated = text[0..<mid] & "..."
    let width = measureText(vg, truncated, fontSize, font)
    if width <= maxWidth:
      low = mid
    else:
      high = mid - 1
  
  if low > 0:
    result = text[0..<low] & "..."
  else:
    result = "..."

# Image creation and drawing procs
proc createImageFromRGBA*(vg: NVGContext, width, height: int, data: seq[uint8]): nanovg.Image =
  ## Create an image from RGBA data
  result = nanovg.NoImage
  if data.len < width * height * 4:
    return nanovg.NoImage

  var dataCopy = data
  result = vg.createImageRGBA(width, height, {}, dataCopy)

proc drawImage*(vg: NVGContext, img: nanovg.Image, x, y, w, h: float32) =
  ## Draw an image at the specified position and size using nanovg.Image handle
  if img == nanovg.NoImage:
    return

  let paint = vg.imagePattern(x, y, w, h, 0.0, img, 1.0)
  vg.beginPath()
  vg.rect(x, y, w, h)
  vg.fillPaint(paint)
  vg.fill()

proc drawRibbonBanner*(vg: NVGContext, x, y, w, h, notchSize, rightOffset, scale: float32,
                       color: Color, bgAlpha: float32) =
  ## Draw a ribbon banner with notch and gradient fill
  let notchX = x + w - rightOffset * scale - notchSize
  let notchTipX = x + w - rightOffset * scale
  let centerY = y + h * 0.5

  vg.beginPath()
  vg.moveTo(x, y)
  vg.lineTo(notchX, y)
  vg.lineTo(notchTipX, centerY)
  vg.lineTo(notchX, y + h)
  vg.lineTo(x, y + h)
  vg.closePath()

  let ribbonPaint = vg.linearGradient(x, y, x, y + h,
    color.withAlpha(bgAlpha),
    Color(r: color.r * 0.85, g: color.g * 0.85, b: color.b * 0.85, a: bgAlpha))
  vg.fillPaint(ribbonPaint)
  vg.fill()

  # Top highlight line
  vg.beginPath()
  vg.moveTo(x + scale, y + scale)
  vg.lineTo(notchX, y + scale)
  vg.strokeColor(Color(r: 1.0, g: 1.0, b: 1.0, a: 0.4 * bgAlpha))
  vg.strokeWidth(scale)
  vg.stroke()

  # Bottom shadow line
  vg.beginPath()
  vg.moveTo(x + scale, y + h - scale)
  vg.lineTo(notchX, y + h - scale)
  vg.strokeColor(Color(r: 0, g: 0, b: 0, a: 0.15 * bgAlpha))
  vg.strokeWidth(scale)
  vg.stroke()

# CJK character detection
proc isCJK*(r: Rune): bool =
  ## Check if a rune is a CJK character
  let c = r.int
  # CJK Unified Ideographs
  if c >= 0x4E00 and c <= 0x9FFF: return true
  # CJK Unified Ideographs Extension A
  if c >= 0x3400 and c <= 0x4DBF: return true
  # CJK Unified Ideographs Extension B
  if c >= 0x20000 and c <= 0x2A6DF: return true
  # Hiragana
  if c >= 0x3040 and c <= 0x309F: return true
  # Katakana
  if c >= 0x30A0 and c <= 0x30FF: return true
  # Hangul Syllables
  if c >= 0xAC00 and c <= 0xD7AF: return true
  # Hangul Jamo
  if c >= 0x1100 and c <= 0x11FF: return true
  # CJK Symbols and Punctuation
  if c >= 0x3000 and c <= 0x303F: return true
  # Fullwidth ASCII variants
  if c >= 0xFF01 and c <= 0xFF5E: return true
  # Halfwidth Katakana
  if c >= 0xFF65 and c <= 0xFF9F: return true
  return false

proc drawTextWithEmoji*(vg: NVGContext, x, y: float32, text: string, fontSize: float32, color: Color, font: Font = NoFont) =
  ## Draw text that may contain emoji characters
  ## Uses emoji_renderer for emoji and regular drawText for other characters
  ## Uses specified font for regular text (defaults to default font if NoFont)
  var currentX = x
  var currentText = ""

  for r in text.runes:
    if isEmoji(r):
      # First draw any accumulated regular text
      if currentText.len > 0:
        drawText(vg, currentX, y, currentText, fontSize, color, font)
        currentX += measureText(vg, currentText, fontSize, font)
        currentText = ""
      # Draw the emoji
      let emojiStr = $r
      drawEmoji(vg, currentX, y, emojiStr, fontSize)
      currentX += measureEmoji(vg, emojiStr, fontSize)
    else:
      currentText.add($r)

  # Draw any remaining regular text
  if currentText.len > 0:
    drawText(vg, currentX, y, currentText, fontSize, color, font)

proc measureTextWithEmoji*(vg: NVGContext, text: string, fontSize: float32, font: Font = NoFont): float32 =
  ## Measure text width that may contain emoji characters
  ## Uses specified font for regular text (defaults to default font if NoFont)
  var totalWidth = 0.0f
  var currentText = ""

  for r in text.runes:
    if isEmoji(r):
      # First measure any accumulated regular text
      if currentText.len > 0:
        totalWidth += measureText(vg, currentText, fontSize, font)
        currentText = ""
      # Measure the emoji
      totalWidth += measureEmoji(vg, $r, fontSize)
    else:
      currentText.add($r)

  # Measure any remaining regular text
  if currentText.len > 0:
    totalWidth += measureText(vg, currentText, fontSize, font)

  return totalWidth

