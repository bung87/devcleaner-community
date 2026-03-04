## Font loading utilities for GLFW + NanoVG

import std/[os, unicode]
import nanovg, nanovg/wrapper as nvgWrapper
import darwin/core_text
import darwin/core_foundation/[cfbase, cfstring, cfcharacterset]
import darwin/foundation
import ./utils
import chronicles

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
  CJKFontId*: int = -1                 ## System CJK font ID (-1 if not loaded)
  EmojiFontId*: int = -1               ## System emoji font ID (-1 if not loaded)

proc fontSupportsChar(ctFont: CTFont, codepoint: uint32): bool =
  ## Check if font supports a specific Unicode character
  let charSet = copyCharacterSet(ctFont)
  if charSet.isNil: return false
  defer: charSet.release()
  return isLongCharacterMember(charSet, codepoint).toBool

proc getFontPathFromCTFont(ctFont: CTFont): string =
  ## Get file path from CTFont
  result = ""
  if ctFont.isNil: return
  
  let urlRef = copyAttribute(ctFont, kCTFontURLAttribute)
  if urlRef.isNil: return
  defer: urlRef.release()
  
  let url = cast[NSURL](urlRef)
  let path = url.fileSystemRepresentation()
  if not path.isNil:
    result = $path

proc loadSystemCJKFont(vg: NVGContext): int =
  ## Try to load a system CJK font
  ## Returns font ID or -1 if failed
  let cjkFontNames = @[
    "PingFangSC-Regular",      # macOS Chinese (现代)
    "PingFangSC-Medium",
    "PingFangSC-Light",
    "HiraginoSans-W3",         # macOS Japanese
    "HiraginoSansGB-W3",       # 冬青黑体简体中文
    "AppleSDGothicNeo-Regular", # macOS Korean
    "STHeitiSC-Light",         # Legacy macOS Chinese
    "Heiti SC",                # 黑体
  ]
  
  for fontName in cjkFontNames:
    let cfName = CFStringCreate(fontName)
    let ctFont = CTFontCreateWithName(cfName, 12.0, nil)
    cfName.release()
    
    if ctFont.isNil: continue
    defer: ctFont.release()
    
    # Verify this font supports CJK (check for 中 U+4E2D)
    if not fontSupportsChar(ctFont, 0x4E2D'u32): continue
    
    let path = getFontPathFromCTFont(ctFont)
    if path.len == 0: continue
    
    let fontId = vg.createFont(fontName, path)
    if fontId != NoFont:
      info "Loaded CJK font", name = fontName, path = path
      return fontId.int
  
  warn "No CJK font found - Chinese/Japanese/Korean text may not render correctly"
  return -1

proc loadSystemEmojiFont(vg: NVGContext): int =
  ## Try to load a system emoji font
  ## Note: NanoVG can't render Apple's bitmap emoji well, but we try anyway
  ## Returns font ID or -1 if failed
  let emojiFontNames = @[
    "Apple Color Emoji",
  ]
  
  for fontName in emojiFontNames:
    let cfName = CFStringCreate(fontName)
    let ctFont = CTFontCreateWithName(cfName, 12.0, nil)
    cfName.release()
    
    if ctFont.isNil: continue
    defer: ctFont.release()
    
    let path = getFontPathFromCTFont(ctFont)
    if path.len == 0: continue
    
    let fontId = vg.createFont(fontName, path)
    if fontId != NoFont:
      info "Loaded emoji font", name = fontName, path = path
      return fontId.int
  
  return -1

proc loadFonts*(vg: NVGContext): int =
  ## Load all Inter font variants from the bundled Inter.ttc collection.
  ## Also loads system CJK and emoji fonts for fallback.
  ## Returns the font ID of the default font (Inter Regular).
  let fontPath = getAppAssetsDir() / "fonts" / "Inter.ttc"

  for font in InterFont:
    let fontIndex = font.ord
    let fontName = InterFontNames[font]
    # Use wrapper directly to avoid nanovg.nim createFontAtIndex recursion bug
    LoadedFonts[font] = nvgWrapper.createFontAtIndex(vg, fontName.cstring, fontPath.cstring, fontIndex.cint).int

  # Load system CJK font for fallback
  CJKFontId = loadSystemCJKFont(vg)
  
  # Load system emoji font for fallback
  EmojiFontId = loadSystemEmojiFont(vg)
  
  # Set up font fallback chain
  let defaultFont = LoadedFonts[ifRegular]
  if defaultFont != -1:
    if CJKFontId != -1:
      discard vg.addFallbackFont(defaultFont.Font, CJKFontId.Font)
      info "Configured font fallback: Inter -> CJK"
    if EmojiFontId != -1:
      discard vg.addFallbackFont(defaultFont.Font, EmojiFontId.Font)
      info "Configured font fallback: Inter -> Emoji"

  result = defaultFont

proc getFontName*(font: InterFont): string =
  ## Get the NanoVG font name for a given Inter font variant
  InterFontNames[font]

proc getFontId*(font: InterFont): int =
  ## Get the loaded font ID for a given Inter font variant.
  ## Returns -1 if the font failed to load.
  LoadedFonts[font]

proc setFont*(vg: NVGContext, font: InterFont) =
  ## Set the current font face to the specified Inter variant
  vg.fontFace(InterFontNames[font].cstring)

proc isCJKCodepoint*(codepoint: int): bool =
  ## Check if a codepoint is a CJK character
  if (codepoint >= 0x4E00 and codepoint <= 0x9FFF) or      # CJK Unified Ideographs
     (codepoint >= 0x3400 and codepoint <= 0x4DBF) or      # CJK Extension A
     (codepoint >= 0x20000 and codepoint <= 0x2A6DF) or    # CJK Extension B
     (codepoint >= 0x3040 and codepoint <= 0x309F) or      # Hiragana
     (codepoint >= 0x30A0 and codepoint <= 0x30FF) or      # Katakana
     (codepoint >= 0xAC00 and codepoint <= 0xD7AF) or      # Korean Hangul
     (codepoint >= 0x3100 and codepoint <= 0x312F) or      # Bopomofo
     (codepoint >= 0x31F0 and codepoint <= 0x31FF):        # Katakana Phonetic Extensions
    return true
  return false

proc isEmojiCodepoint*(codepoint: int): bool =
  ## Check if a codepoint is an emoji
  if (codepoint >= 0x1F600 and codepoint <= 0x1F64F) or  # Emoticons
     (codepoint >= 0x1F300 and codepoint <= 0x1F5FF) or  # Misc Symbols and Pictographs
     (codepoint >= 0x2600 and codepoint <= 0x26FF) or    # Misc symbols
     (codepoint >= 0x2700 and codepoint <= 0x27BF) or    # Dingbats
     (codepoint >= 0x1F900 and codepoint <= 0x1F9FF) or  # Supplemental Symbols
     (codepoint >= 0x1F680 and codepoint <= 0x1F6FF) or  # Transport and Map
     (codepoint >= 0x2B50 and codepoint <= 0x2B55):      # Stars
    return true
  return false

proc textNeedsCJKFont*(text: string): bool =
  ## Check if text contains CJK characters that need CJK font
  if CJKFontId == -1: return false  # No CJK font available
  for r in text.runes:
    if isCJKCodepoint(r.int):
      return true
  return false

proc textNeedsEmojiFont*(text: string): bool =
  ## Check if text contains emoji that need emoji font
  if EmojiFontId == -1: return false  # No emoji font available
  for r in text.runes:
    if isEmojiCodepoint(r.int):
      return true
  return false

proc getFontForText*(text: string, preferBold: bool = false): string =
  ## Get the best font name for rendering the given text.
  ## Returns Inter font name by default.
  ## Note: NanoVG's font fallback chain handles CJK/emoji automatically.
  ## 
  ## Usage:
  ##   vg.fontFace(getFontForText("Hello 世界").cstring)
  ##   vg.fontFace(getFontForText("Hello").cstring)
  
  # Return appropriate Inter variant - the font fallback chain will handle CJK
  if preferBold:
    return InterFontNames[ifBold]
  return InterFontNames[ifRegular]

proc setFontForText*(vg: NVGContext, text: string, preferBold: bool = false) =
  ## Set the font face based on text content.
  ## Uses Inter font - NanoVG's fallback chain handles CJK/emoji automatically.
  let fontName = getFontForText(text, preferBold)
  vg.fontFace(fontName.cstring)
