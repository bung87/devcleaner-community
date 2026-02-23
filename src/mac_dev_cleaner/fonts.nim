## Font loading utilities for GLFW + NanoVG

import nanovg, std/os
import nanovg/wrapper as nvgWrapper
import darwin/core_foundation
import darwin/core_text
import ./utils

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


type
  InterFont* = enum
    ## Inter font variants from Inter.ttc collection
    ifRegular                    ## 0: Inter Regular
    ifBlack                      ## 1: Inter Black
    ifBlackItalic                ## 2: Inter Black Italic
    ifItalic                     ## 3: Inter Italic
    ifThin                       ## 4: Inter Thin
    ifThinItalic                 ## 5: Inter Thin Italic
    ifLight                      ## 6: Inter Light
    ifLightItalic                ## 7: Inter Light Italic
    ifExtraLight                 ## 8: Inter ExtraLight
    ifExtraLightItalic           ## 9: Inter ExtraLight Italic
    ifMedium                     ## 10: Inter Medium
    ifMediumItalic               ## 11: Inter Medium Italic
    ifSemiBold                   ## 12: Inter SemiBold
    ifSemiBoldItalic             ## 13: Inter SemiBold Italic
    ifBold                       ## 14: Inter Bold
    ifBoldItalic                 ## 15: Inter Bold Italic
    ifExtraBold                  ## 16: Inter ExtraBold
    ifExtraBoldItalic            ## 17: Inter ExtraBold Italic
    ifDisplayBlack               ## 18: Inter Display Black
    ifDisplayBlackItalic         ## 19: Inter Display Black Italic
    ifDisplayRegular             ## 20: Inter Display Regular
    ifDisplayItalic              ## 21: Inter Display Italic
    ifDisplayThin                ## 22: Inter Display Thin
    ifDisplayThinItalic          ## 23: Inter Display Thin Italic
    ifDisplayLight               ## 24: Inter Display Light
    ifDisplayLightItalic         ## 25: Inter Display Light Italic
    ifDisplayExtraLight          ## 26: Inter Display ExtraLight
    ifDisplayExtraLightItalic    ## 27: Inter Display ExtraLight Italic
    ifDisplayMedium              ## 28: Inter Display Medium
    ifDisplayMediumItalic        ## 29: Inter Display Medium Italic
    ifDisplaySemiBold            ## 30: Inter Display SemiBold
    ifDisplaySemiBoldItalic      ## 31: Inter Display SemiBold Italic
    ifDisplayBold                ## 32: Inter Display Bold
    ifDisplayBoldItalic          ## 33: Inter Display Bold Italic
    ifDisplayExtraBold           ## 34: Inter Display ExtraBold
    ifDisplayExtraBoldItalic     ## 35: Inter Display ExtraBold Italic

const
  InterFontNames*: array[InterFont, string] = [
    "inter-regular",
    "inter-black",
    "inter-black-italic",
    "inter-italic",
    "inter-thin",
    "inter-thin-italic",
    "inter-light",
    "inter-light-italic",
    "inter-extralight",
    "inter-extralight-italic",
    "inter-medium",
    "inter-medium-italic",
    "inter-semibold",
    "inter-semibold-italic",
    "inter-bold",
    "inter-bold-italic",
    "inter-extrabold",
    "inter-extrabold-italic",
    "inter-display-black",
    "inter-display-black-italic",
    "inter-display-regular",
    "inter-display-italic",
    "inter-display-thin",
    "inter-display-thin-italic",
    "inter-display-light",
    "inter-display-light-italic",
    "inter-display-extralight",
    "inter-display-extralight-italic",
    "inter-display-medium",
    "inter-display-medium-italic",
    "inter-display-semibold",
    "inter-display-semibold-italic",
    "inter-display-bold",
    "inter-display-bold-italic",
    "inter-display-extrabold",
    "inter-display-extrabold-italic",
  ]

var
  LoadedFonts*: array[InterFont, int]  ## Loaded font IDs for each variant

proc loadFonts*(vg: NVGContext): int =
  ## Load all Inter font variants from the bundled Inter.ttc collection.
  ## Returns the font ID of the default font (Inter Regular).
  let fontPath = getAppAssetsDir() / "fonts" / "Inter.ttc"

  for font in InterFont:
    let fontIndex = font.ord
    let fontName = InterFontNames[font]
    # Use wrapper directly to avoid nanovg.nim createFontAtIndex recursion bug
    LoadedFonts[font] = nvgWrapper.createFontAtIndex(vg, fontName, fontPath, fontIndex.cint).int

  result = LoadedFonts[ifRegular]

proc getFontName*(font: InterFont): string =
  ## Get the NanoVG font name for a given Inter font variant
  InterFontNames[font]

proc getFontId*(font: InterFont): int =
  ## Get the loaded font ID for a given Inter font variant.
  ## Returns -1 if the font failed to load.
  LoadedFonts[font]

proc setFont*(vg: NVGContext, font: InterFont) =
  ## Set the current font face to the specified Inter variant
  vg.fontFace(InterFontNames[font])
