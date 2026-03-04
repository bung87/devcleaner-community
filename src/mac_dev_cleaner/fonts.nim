## Font loading utilities for GLFW + NanoVG

import std/[os, unicode]
import nanovg, nanovg/wrapper as nvgWrapper
import darwin/core_text
import darwin/core_foundation/[cfbase, cfstring, cfcharacterset]
import darwin/foundation
import ./utils
import chronicles

type
  InterFont = enum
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
  InterFontNames: array[InterFont, string] = [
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
  InterFontHandles: array[InterFont, Font]  ## Loaded font handles for each variant
  CJKFontId: Font = NoFont             ## System CJK font handle (NoFont if not loaded)
  EmojiFontId: Font = NoFont           ## System emoji font handle (NoFont if not loaded)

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

proc loadSystemCJKFont(vg: NVGContext): Font =
  ## Try to load a system CJK font
  ## Returns font handle or NoFont if failed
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
      return fontId
  
  warn "No CJK font found - Chinese/Japanese/Korean text may not render correctly"
  return NoFont

proc loadSystemEmojiFont(vg: NVGContext): Font =
  ## Try to load a system emoji font
  ## Note: NanoVG can't render Apple's bitmap emoji well, but we try anyway
  ## Returns font handle or NoFont if failed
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
      return fontId
  
  return NoFont

proc loadFonts*(vg: NVGContext) =
  ## Load all Inter font variants from the bundled Inter.ttc collection.
  ## Also loads system CJK and emoji fonts for fallback.
  let fontPath = getAppAssetsDir() / "fonts" / "Inter.ttc"

  for font in InterFont:
    let fontIndex = font.ord
    let fontName = InterFontNames[font]
    # Use wrapper directly to avoid nanovg.nim createFontAtIndex recursion bug
    InterFontHandles[font] = nvgWrapper.createFontAtIndex(vg, fontName.cstring, fontPath.cstring, fontIndex.cint)

  # Load system CJK font for fallback
  CJKFontId = loadSystemCJKFont(vg)

  # Load system emoji font for fallback
  EmojiFontId = loadSystemEmojiFont(vg)

  # Set up font fallback chain
  let defaultFont = InterFontHandles[ifRegular]
  if defaultFont != NoFont:
    if CJKFontId != NoFont:
      discard vg.addFallbackFont(defaultFont, CJKFontId)
      info "Configured font fallback: Inter -> CJK"
    if EmojiFontId != NoFont:
      discard vg.addFallbackFont(defaultFont, EmojiFontId)
      info "Configured font fallback: Inter -> Emoji"

proc isCJKCodepoint(codepoint: int): bool =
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

proc isEmojiCodepoint(codepoint: int): bool =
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

proc textNeedsCJKFont(text: string): bool =
  ## Check if text contains CJK characters that need CJK font
  if CJKFontId == NoFont: return false  # No CJK font available
  for r in text.runes:
    if isCJKCodepoint(r.int):
      return true
  return false

proc textNeedsEmojiFont(text: string): bool =
  ## Check if text contains emoji that need emoji font
  if EmojiFontId == NoFont: return false  # No emoji font available
  for r in text.runes:
    if isEmojiCodepoint(r.int):
      return true
  return false

proc getFontForText*(text: string, preferBold: bool = false): Font =
  ## Get the best font handle for rendering the given text.
  ## Analyzes text content and returns appropriate font for the script type.
  ## For CJK text, returns CJK font if available.
  ## For emoji text, returns emoji font if available.
  ## Otherwise returns Inter Regular or Bold.
  ##
  ## Usage:
  ##   drawText(vg, x, y, "Hello 世界", 14.0, color, getFontForText("Hello 世界"))
  ##   let textWidth = measureText(vg, "Hello 世界", 14.0, getFontForText("Hello 世界"))

  # Check if text contains CJK characters
  if CJKFontId != NoFont and textNeedsCJKFont(text):
    return CJKFontId

  # Check if text contains emoji
  if EmojiFontId != NoFont and textNeedsEmojiFont(text):
    return EmojiFontId

  # Return appropriate Inter variant for Latin text
  if preferBold:
    return InterFontHandles[ifBold]
  return InterFontHandles[ifRegular]

proc getLatinFont*(preferBold: bool = false): Font =
  ## Get the Latin font handle directly (Inter Regular or Bold).
  ## Use this for formatted values like durations ("1.5s"), file sizes ("1.2 MB"),
  ## or timestamps that are guaranteed to contain only Latin characters.
  ## For user-facing text that may contain CJK or emoji, use getFontForText instead.
  ##
  ## Usage:
  ##   let font = getLatinFont(preferBold=false)  # Pre-compute once before a loop
  ##   drawText(vg, x, y, durationStr, 12.0, color, font)
  if preferBold:
    return InterFontHandles[ifBold]
  return InterFontHandles[ifRegular]
