## Font loading utilities for GLFW + NanoVG

import nanovg, std/os

proc loadFonts*(vg: NVGContext, defaultFont: string): int =
  ## Load default fonts
  ## Returns the font handle for the default font
  
  # Try to load system fonts on macOS
  let systemFontPaths = [
    "/System/Library/Fonts/Helvetica.ttc",
    "/System/Library/Fonts/SFNSDisplay.ttf",
    "/System/Library/Fonts/SFNS.ttf",
    "/Library/Fonts/Arial.ttf",
    "/System/Library/Fonts/HelveticaNeue.ttc",
    "/System/Library/Fonts/SF-Pro-Display-Regular.otf",
    "/System/Library/Fonts/SF-Pro-Text-Regular.otf",
  ]
  
  # Try to load a system font
  for fontPath in systemFontPaths:
    if fileExists(fontPath):
      let fontId = vg.createFont("default", fontPath)
      if fontId != NoFont:
        return fontId.int
  
  # If no system font found, return 0 (NanoVG will use default)
  result = 0
