## Font loading utilities for GLFW + NanoVG

import nanovg, std/os
import darwin/core_foundation
import darwin/core_text
import ./utils
# Missing Core Foundation / Core Text bindings
# TODO: These should be added to the darwin library:
#   - CFURLRef, CFURLGetFileSystemRepresentation -> darwin/core_foundation/cfurl.nim
#   - kCTFontURLAttribute, CTFontCopyAttribute -> darwin/core_text/ctfont.nim

type
  CFURLRef* = ptr object of CFObject

proc CFURLGetFileSystemRepresentation*(url: CFURLRef, resolveAgainstBase: bool, buffer: ptr uint8, maxBufLen: CFIndex): bool {.importc.}

# CTFont attribute keys
var kCTFontURLAttribute* {.importc.}: CFString

proc CTFontCopyAttribute*(font: CTFont, attribute: CFString): CFObject {.importc.}

proc getFontPath*(fontName: string): string =
  let cfName = CFStringCreateWithCString(nil, fontName.cstring, kCFStringEncodingUTF8)
  if cfName.isNil: return ""

  let font = CTFontCreateWithName(cfName, 0.0, nil)
  release(cfName)
  if font.isNil: return ""

  let url = cast[CFURLRef](CTFontCopyAttribute(font, kCTFontURLAttribute))
  release(font)
  if url.isNil: return ""

  var buffer: array[1024, uint8]

  if CFURLGetFileSystemRepresentation(url, true, buffer[0].addr, buffer.len.cint):
    release(url)
    return $ cast[cstring](buffer[0].addr)
  else:
    release(url)
    return ""



#[
# Old loadFonts - only used system fonts
proc loadFonts*(vg: NVGContext, defaultFont: string): int =
  let fontNames = @[
    ".AppleSystemUIFont",
    "SF Pro Display",
    "Helvetica Neue",
    "Helvetica",
    "Arial",
  ]

  for fontName in fontNames:
    let fontPath = getFontPath(fontName)
    if fontPath.len > 0 and fileExists(fontPath):
      try:
        let fontId = vg.createFont("default", fontPath)
        if fontId != NoFont:
          return fontId.int
      except NVGError:
        discard

  result = 0
]#

proc loadFonts*(vg: NVGContext, defaultFont: string): int =
  ## Load bundled Inter font
  let fontPath = getAppAssetsDir() / "fonts" / "Inter.ttc"
  result = vg.createFont("default", fontPath).int
