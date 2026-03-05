## Font loading utilities for GLFW + NanoVG

import std/[os, unicode]
import nanovg, nanovg/wrapper as nvgWrapper
import darwin/core_text
import darwin/core_foundation/[cfbase, cfstring, cfcharacterset]
import darwin/foundation
import darwin/objc/runtime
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

  FontCategory* = enum
    fcMonospace     # Code/spreadsheet cells
    fcSansSerif     # UI elements, headers
    fcCJK           # Chinese, Japanese, Korean
    fcArabic        # Arabic, Hebrew (RTL)
    fcEmoji         # Emoji and symbols
    fcFallback      # Last resort fallback

  FontInfo* = object
    name*: string
    path*: string
    category*: FontCategory
    handle*: Font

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
  gFonts*: seq[FontInfo] = @[]
  gDefaultFont*: Font = NoFont
  gMonospaceFont*: Font = NoFont
  gCJKFont*: Font = NoFont
  gEmojiFont*: Font = NoFont

proc isMonospaceFont(ctFont: CTFont): bool =
  (getSymbolicTraits(ctFont) and kCTFontTraitMonoSpace) != 0

proc hasColorGlyphs(ctFont: CTFont): bool =
  (getSymbolicTraits(ctFont) and kCTFontTraitColorGlyphs) != 0

proc fontSupportsChar(ctFont: CTFont, codepoint: uint32): bool =
  ## Check if font supports a specific Unicode character
  let charSet = copyCharacterSet(ctFont)
  if charSet.isNil: return false
  defer: charSet.release()
  return isLongCharacterMember(charSet, codepoint).toBool

proc detectCategory(ctFont: CTFont): FontCategory =
  ## Detect font category based on capabilities
  # Skip emoji fonts - NanoVG can't render Apple's bitmap emoji
  if hasColorGlyphs(ctFont):
    return fcFallback

  if isMonospaceFont(ctFont):
    return fcMonospace

  # Check CJK support using representative characters
  if fontSupportsChar(ctFont, 0x4E2D'u32) or
     fontSupportsChar(ctFont, 0x3042'u32) or
     fontSupportsChar(ctFont, 0xAC00'u32):
    return fcCJK

  # Check Arabic support using Alif (U+0627)
  if fontSupportsChar(ctFont, 0x0627'u32):
    return fcArabic

  return fcSansSerif

proc getFontPathFromCTFont(ctFont: CTFont): string =
  result = ""
  if ctFont.isNil: return

  let urlRef = copyAttribute(ctFont, kCTFontURLAttribute)
  if urlRef.isNil: return
  defer: urlRef.release()

  let url = cast[NSURL](urlRef)
  let path = url.fileSystemRepresentation()
  if not path.isNil:
    result = $path

# Untyped CFArray for font enumeration
type CFArrayRef = ptr object of CFPropertyList
proc CFArrayGetCount*(a: CFArrayRef): CFIndex {.importc.}
proc CFArrayGetValueAtIndex*(a: CFArrayRef, i: CFIndex): pointer {.importc.}
proc CTFontDescriptorCreateMatchingFontDescriptorsRaw(desc: CTFontDescriptor, attrs: pointer): CFArrayRef {.importc: "CTFontDescriptorCreateMatchingFontDescriptors".}

proc tryLoadFont(vg: NVGContext, ctFont: CTFont, name: string = ""): bool =
  if ctFont.isNil: return false
  let path = getFontPathFromCTFont(ctFont)
  if path.len == 0: return false
  let fontName = if name.len > 0: name else: $cast[NSString](copyPostScriptName(ctFont))
  let category = detectCategory(ctFont)

  let handle = vg.createFont(fontName, path)
  if handle != NoFont:
    gFonts.add(FontInfo(name: fontName, path: path, category: category, handle: handle))
    info "Loaded font", name = fontName, path = path, category = category
    return true
  warn "Failed to load font", name = fontName, path = path
  return false

proc loadFontsDynamically*(vg: NVGContext) =
  ## Load fonts dynamically from system
  gFonts.setLen(0)

  # 1. Load system UI font (sans-serif default)
  var sysFont = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 12.0, nil)
  if tryLoadFont(vg, sysFont, "System UI"):
    gDefaultFont = gFonts[^1].handle
  if not sysFont.isNil: sysFont.release()

  # If system UI font failed, try explicit font names
  if gDefaultFont == NoFont:
    let fallbackFonts = @[
      "SFPro-Regular",
      "SFProText-Regular",
      "HelveticaNeue",
      "Helvetica",
      "Arial"
    ]
    for fontName in fallbackFonts:
      let cfName = CFStringCreate(fontName)
      let ctFont = CTFontCreateWithName(cfName, 12.0, nil)
      cfName.release()
      if not ctFont.isNil:
        if tryLoadFont(vg, ctFont, fontName):
          gDefaultFont = gFonts[^1].handle
          info "Loaded fallback default font", name = fontName
        ctFont.release()
        if gDefaultFont != NoFont:
          break

  # 2. Load system monospace font
  var monoFont = CTFontCreateUIFontForLanguage(kCTFontUIFontUserFixedPitch, 12.0, nil)
  if tryLoadFont(vg, monoFont, "System Monospace"):
    gMonospaceFont = gFonts[^1].handle
  if not monoFont.isNil: monoFont.release()

  # 3. Enumerate all fonts and find best for each category
  let allDesc = CTFontDescriptorCreateWithAttributes(nil)
  if not allDesc.isNil:
    defer: allDesc.release()
    let descriptors = CTFontDescriptorCreateMatchingFontDescriptorsRaw(allDesc, nil)
    if not descriptors.isNil:
      defer: descriptors.release()
      let count = CFArrayGetCount(descriptors)
      var seen: seq[string] = @[]

      for i in 0 ..< min(count, 200):
        let desc = cast[CTFontDescriptor](CFArrayGetValueAtIndex(descriptors, i))
        if desc.isNil: continue

        let psNameRef = copyAttribute(desc, kCTFontPostScriptNameKey)
        if psNameRef.isNil: continue
        defer: psNameRef.release()

        let psName = cast[CFString](psNameRef)
        let fontName = $cast[NSString](psName)
        if fontName in seen: continue
        seen.add(fontName)

        let cfName = CFStringCreate(fontName)
        let ctFont = CTFontCreateWithName(cfName, 12.0, nil)
        cfName.release()
        if ctFont.isNil: continue
        defer: ctFont.release()

        let category = detectCategory(ctFont)
        let path = getFontPathFromCTFont(ctFont)

        var shouldLoad = false
        case category:
        of fcCJK:
          if gCJKFont == NoFont: shouldLoad = true
        of fcMonospace:
          if gMonospaceFont == NoFont: shouldLoad = true
        of fcEmoji, fcFallback:
          discard
        else:
          discard

        if shouldLoad and path.len > 0:
          let handle = vg.createFont(fontName, path)
          if handle != NoFont:
            gFonts.add(FontInfo(name: fontName, path: path, category: category, handle: handle))
            info "Loaded font", name = fontName, path = path, category = category
            case category:
            of fcCJK: gCJKFont = handle
            of fcMonospace: gMonospaceFont = handle
            else: discard

  # If no CJK font found in enumeration, try explicit CJK fonts
  if gCJKFont == NoFont:
    let cjkFallbackFonts = @[
      "PingFangSC-Regular",
      "PingFangSC-Medium",
      "PingFangSC-Light",
      "STHeitiSC-Light",
      "Heiti SC",
      "HiraginoSans-W3",
      "HiraginoSansGB-W3",
      "AppleSDGothicNeo-Regular",
      "NotoSansCJK-Regular",
      "SourceHanSans-Regular",
    ]
    for fontName in cjkFallbackFonts:
      let cfName = CFStringCreate(fontName)
      let ctFont = CTFontCreateWithName(cfName, 12.0, nil)
      cfName.release()
      if not ctFont.isNil:
        let category = detectCategory(ctFont)
        if category == fcCJK:
          if tryLoadFont(vg, ctFont, fontName):
            gCJKFont = gFonts[^1].handle
            info "Loaded fallback CJK font", name = fontName
            ctFont.release()
            break
        ctFont.release()

  # Configure font fallback chain
  if gDefaultFont != NoFont and gCJKFont != NoFont:
    discard vg.addFallbackFont(gDefaultFont, gCJKFont)
    info "Configured font fallback: default -> CJK"

  if gDefaultFont != NoFont and gMonospaceFont != NoFont:
    discard vg.addFallbackFont(gMonospaceFont, gDefaultFont)
    info "Configured font fallback: monospace -> default"

  info "Font loading complete",
    total = gFonts.len,
    default = gDefaultFont.int,
    monospace = gMonospaceFont.int,
    cjk = gCJKFont.int

proc loadInterFonts(vg: NVGContext) =
  ## Load all Inter font variants from the bundled Inter.ttc collection
  let fontPath = getAppAssetsDir() / "fonts" / "Inter.ttc"

  for font in InterFont:
    let fontIndex = font.ord
    let fontName = InterFontNames[font]
    InterFontHandles[font] = nvgWrapper.createFontAtIndex(vg, fontName.cstring, fontPath.cstring, fontIndex.cint)

proc loadFonts*(vg: NVGContext) =
  ## Load all fonts - Inter for UI and system fonts for CJK/emoji
  loadInterFonts(vg)
  loadFontsDynamically(vg)

proc detectScript*(text: string): FontCategory =
  ## Detect the primary script of text
  if text.len == 0: return fcSansSerif

  var hasCJK = false
  var hasEmoji = false
  var hasArabic = false
  var nonAsciiCount = 0

  for r in text.runes:
    let ru = r.int

    if ru < 128:
      continue

    inc nonAsciiCount

    if (ru >= 0x1F600 and ru <= 0x1F64F) or
       (ru >= 0x1F300 and ru <= 0x1F5FF) or
       (ru >= 0x2600 and ru <= 0x26FF) or
       (ru >= 0x2700 and ru <= 0x27BF) or
       (ru >= 0x1F900 and ru <= 0x1F9FF) or
       (ru >= 0x1F680 and ru <= 0x1F6FF) or
       (ru >= 0x2B50 and ru <= 0x2B55):
      hasEmoji = true

    if (ru >= 0x4E00 and ru <= 0x9FFF) or
       (ru >= 0x3400 and ru <= 0x4DBF) or
       (ru >= 0x20000 and ru <= 0x2A6DF) or
       (ru >= 0x3040 and ru <= 0x309F) or
       (ru >= 0x30A0 and ru <= 0x30FF) or
       (ru >= 0xAC00 and ru <= 0xD7AF) or
       (ru >= 0x3100 and ru <= 0x312F) or
       (ru >= 0x31F0 and ru <= 0x31FF):
      hasCJK = true

    if (ru >= 0x0600 and ru <= 0x06FF) or
       (ru >= 0x0750 and ru <= 0x077F) or
       (ru >= 0x0590 and ru <= 0x05FF) or
       (ru >= 0xFB50 and ru <= 0xFDFF):
      hasArabic = true

    if hasCJK and nonAsciiCount >= 3:
      break

  if hasCJK: return fcCJK
  if hasArabic: return fcArabic
  if hasEmoji: return fcEmoji
  return fcSansSerif

proc getFontForText*(text: string, preferBold: bool = false): Font =
  ## Get the best font handle for rendering the given text
  let script = detectScript(text)

  case script:
  of fcCJK:
    if gCJKFont != NoFont: return gCJKFont
  of fcArabic:
    if gDefaultFont != NoFont: return gDefaultFont
  else:
    discard

  # Check if text contains emoji (for Inter font fallback)
  if gCJKFont != NoFont:
    for r in text.runes:
      let ru = r.int
      if (ru >= 0x4E00 and ru <= 0x9FFF) or
         (ru >= 0x3400 and ru <= 0x4DBF) or
         (ru >= 0x3040 and ru <= 0x309F) or
         (ru >= 0x30A0 and ru <= 0x30FF) or
         (ru >= 0xAC00 and ru <= 0xD7AF):
        return gCJKFont

  if preferBold:
    return InterFontHandles[ifBold]
  return InterFontHandles[ifRegular]

proc getLatinFont*(preferBold: bool = false): Font =
  ## Get the Latin font handle directly (Inter Regular or Bold)
  if preferBold:
    return InterFontHandles[ifBold]
  return InterFontHandles[ifRegular]

proc getDefaultFont*(): Font =
  if gDefaultFont != NoFont: return gDefaultFont
  return InterFontHandles[ifRegular]

proc getMonospaceFont*(): Font =
  if gMonospaceFont != NoFont: return gMonospaceFont
  return getDefaultFont()

proc hasFontLoaded*(): bool =
  gFonts.len > 0 or InterFontHandles[ifRegular] != NoFont
