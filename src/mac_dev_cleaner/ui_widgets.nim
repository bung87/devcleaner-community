## UI Widgets Module
## Provides reusable UI widget drawing functions using NanoVG
## All functions take NVGContext as first parameter for easy composition

import nanovg
import ./theme

export nanovg.Color

proc drawStyledButton*(vg: NVGContext, x, y, w, h: float32, text: string, hovered: bool,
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
  vg.beginPath()
  vg.roundedRect(x, y + 2.0 * scale, w, h, r)
  vg.fillColor(Color(r: 0, g: 0, b: 0, a: 0.08))
  vg.fill()

  # Draw button background with gradient
  vg.beginPath()
  vg.roundedRect(x, y, w, h, r)
  let bgPaint = vg.linearGradient(x, y, x, y + h,
    Color(r: bgColor.r, g: bgColor.g, b: bgColor.b, a: 1.0),
    Color(r: bgColor.r * 0.9, g: bgColor.g * 0.9, b: bgColor.b * 0.9, a: 1.0))
  vg.fillPaint(bgPaint)
  vg.fill()

  # Draw top highlight line for 3D effect (full width, same corner radius)
  vg.beginPath()
  vg.roundedRect(x, y, w, h * 0.55, r)
  vg.fillColor(Color(r: 1.0, g: 1.0, b: 1.0, a: 0.1))
  vg.fill()

  # Draw subtle border (inset by 0.5px for crisp edges)
  vg.beginPath()
  vg.roundedRect(x + 0.5, y + 0.5, w - 1.0, h - 1.0, r - 0.5)
  vg.strokeColor(Color(r: 0, g: 0, b: 0, a: 0.1))
  vg.strokeWidth(1.0)
  vg.stroke()

  # Draw button text
  vg.fontSize(13 * scale)
  vg.fontFace("inter-regular")
  vg.fillColor(textColor)
  vg.textAlign(haCenter, vaMiddle)
  discard vg.text(x + w / 2, y + h / 2 + 1.0 * scale, text)
