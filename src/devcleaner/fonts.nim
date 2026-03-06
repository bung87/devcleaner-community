## Font loading utilities for GLFW + NanoVG

import std/[os, unicode, strutils]
import nanovg, nanovg/wrapper as nvgWrapper
import darwin/core_text
import darwin/core_foundation/[cfbase, cfstring, cfcharacterset, cfdictionary]
import darwin/foundation
import darwin/objc/runtime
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

  FontCategory* = enum
    fcMonospace     # Code/spreadsheet cells
    fcSansSerif     # UI elements, headers
    fcSerif         # Serif fonts for body text
    fcChinese       # Simplified/Traditional Chinese
    fcJapanese      # Japanese (Hiragana, Katakana, Kanji)
    fcKorean        # Korean (Hangul)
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
  gMonospaceFont*: Font = NoFont
  gChineseFont*: Font = NoFont
  gJapaneseFont*: Font = NoFont
  gKoreanFont*: Font = NoFont
  gEmojiFont*: Font = NoFont

proc isMonospaceFont(ctFont: CTFont): bool =
  (getSymbolicTraits(ctFont) and kCTFontTraitMonoSpace) != 0

proc hasColorGlyphs(ctFont: CTFont): bool =
  (getSymbolicTraits(ctFont) and kCTFontTraitColorGlyphs) != 0

proc detectCategory(ctFont: CTFont, fontName: string = ""): FontCategory =
  ## Detect font category based on font name and capabilities
  ## Note: Only categorize fonts with clear CJK naming patterns
  if hasColorGlyphs(ctFont):
    return fcEmoji

  if isMonospaceFont(ctFont):
    return fcMonospace

  let nameLower = fontName.toLowerAscii()

  # Check Arabic fonts by name (Geeza, Al Nile, Al Tarikh, etc.)
  if nameLower.contains("geeza") or nameLower.contains("alnile") or
     nameLower.contains("altarikh") or nameLower.contains("albayan") or
     nameLower.contains("damascus") or nameLower.contains("kufi"):
    return fcArabic

  # Check Japanese fonts by name (Hiragino, YuMincho, YuGothic, Osaka, Takao, etc.)
  # Also check for .ttc font collection files that may contain Japanese fonts
  if nameLower.contains("hiragino") or nameLower.contains("yugothic") or
     nameLower.contains("yumincho") or nameLower.contains("osaka") or
     nameLower.contains("takao") or nameLower.contains("kyokasho") or
     nameLower.contains("hiramaru") or nameLower.contains("ヒラギノ"):
    return fcJapanese

  # Check Korean fonts by name (AppleSDGothic, Nanum, etc.)
  if nameLower.contains("applesdgothic") or nameLower.contains("nanum"):
    return fcKorean

  # Check Chinese fonts by name (PingFang, Heiti, STHeiti, STSong, etc.)
  if nameLower.contains("pingfang") or nameLower.contains("heiti") or
     nameLower.contains("stsong") or nameLower.contains("stfangsong"):
    return fcChinese

  # Check for serif fonts by name (Times, Georgia, Palatino, etc.)
  # Also includes typewriter fonts which are typically serif
  if nameLower.contains("times") or nameLower.contains("georgia") or
     nameLower.contains("palatino") or nameLower.contains("serif") or
     nameLower.contains("garamond") or nameLower.contains("bodoni") or
     nameLower.contains("didot") or nameLower.contains("hoefler") or
     nameLower.contains("typewriter"):
    return fcSerif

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
  let category = detectCategory(ctFont, fontName)

  let handle = vg.createFont(fontName, path)
  if handle != NoFont:
    gFonts.add(FontInfo(name: fontName, path: path, category: category, handle: handle))
    info "Loaded font", name = fontName, path = path, category = category
    return true
  warn "Failed to load font", name = fontName, path = path
  return false

proc loadFontsDynamically*(vg: NVGContext) =
  ## Load fonts dynamically from system
  ## Adapted from crown_excel/src/crown_excel/fonts.nim
  gFonts.setLen(0)
  gMonospaceFont = NoFont
  gChineseFont = NoFont
  gJapaneseFont = NoFont
  gKoreanFont = NoFont

  # Enumerate all fonts and find best for each category
  # Create an empty mutable dictionary for font descriptor attributes
  let emptyDict = CFDictionaryCreateMutable[CFString, CFPropertyList](nil, 0, kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks)
  defer: emptyDict.release()
  let allDesc = CTFontDescriptorCreateWithAttributes(cast[CFDictionary[CFString, CFPropertyList]](emptyDict))
  if not allDesc.isNil:
    defer: allDesc.release()
    let descriptors = CTFontDescriptorCreateMatchingFontDescriptorsRaw(allDesc, nil)
    if not descriptors.isNil:
      defer: descriptors.release()
      let count = CFArrayGetCount(descriptors)
      var seen: seq[string] = @[]

      for i in 0 ..< min(count, 500):  # Limit to avoid loading too many
        let desc = cast[CTFontDescriptor](CFArrayGetValueAtIndex(descriptors, i))
        if desc.isNil: continue

        let psNameRef = copyAttribute(desc, kCTFontPostScriptNameKey)
        if psNameRef.isNil: continue
        defer: psNameRef.release()

        let psName = cast[CFString](psNameRef)
        let fontName = $cast[NSString](psName)
        if fontName in seen: continue
        seen.add(fontName)

        # Create CTFont to check capabilities
        let cfName = CFStringCreate(fontName)
        let ctFont = CTFontCreateWithName(cfName, 12.0, nil)
        cfName.release()
        if ctFont.isNil: continue

        let category = detectCategory(ctFont, fontName)
        let path = getFontPathFromCTFont(ctFont)

        # Only load if we need this category and don't have it yet
        var shouldLoad = false
        case category:
        of fcChinese:
          if gChineseFont == NoFont: shouldLoad = true
        of fcJapanese:
          if gJapaneseFont == NoFont: shouldLoad = true
        of fcKorean:
          if gKoreanFont == NoFont: shouldLoad = true
        of fcMonospace:
          if gMonospaceFont == NoFont: shouldLoad = true
        of fcSansSerif, fcSerif, fcArabic, fcEmoji, fcFallback:
           discard

        if shouldLoad and path.len > 0:
          let handle = vg.createFont(fontName, path)
          if handle != NoFont:
            gFonts.add(FontInfo(name: fontName, path: path, category: category, handle: handle))
            info "Loaded font", name = fontName, path = path, category = category
            case category:
            of fcChinese: gChineseFont = handle
            of fcJapanese: gJapaneseFont = handle
            of fcKorean: gKoreanFont = handle
            of fcMonospace: gMonospaceFont = handle
            else: discard
        ctFont.release()

  # Log warnings if any CJK fonts were not found during enumeration
  if gChineseFont == NoFont:
    warn "No Chinese font found during enumeration"
  if gJapaneseFont == NoFont:
    warn "No Japanese font found during enumeration"
  if gKoreanFont == NoFont:
    warn "No Korean font found during enumeration"

  # Configure font fallback chain for mixed script rendering
  # Use Inter Regular as the base font for fallback
  let interRegular = InterFontHandles[ifRegular]
  if interRegular != NoFont:
    if gChineseFont != NoFont:
      discard vg.addFallbackFont(interRegular, gChineseFont)
      info "Configured font fallback: Inter -> Chinese"

    if gJapaneseFont != NoFont:
      discard vg.addFallbackFont(interRegular, gJapaneseFont)
      info "Configured font fallback: Inter -> Japanese"

    if gKoreanFont != NoFont:
      discard vg.addFallbackFont(interRegular, gKoreanFont)
      info "Configured font fallback: Inter -> Korean"

  if gMonospaceFont != NoFont and interRegular != NoFont:
    discard vg.addFallbackFont(gMonospaceFont, interRegular)
    info "Configured font fallback: monospace -> Inter"

  # Add direct fallback from monospace to CJK fonts for code editor
  if gMonospaceFont != NoFont and gChineseFont != NoFont:
    discard vg.addFallbackFont(gMonospaceFont, gChineseFont)
    info "Configured font fallback: monospace -> Chinese"

  if gMonospaceFont != NoFont and gJapaneseFont != NoFont:
    discard vg.addFallbackFont(gMonospaceFont, gJapaneseFont)
    info "Configured font fallback: monospace -> Japanese"

  if gMonospaceFont != NoFont and gKoreanFont != NoFont:
    discard vg.addFallbackFont(gMonospaceFont, gKoreanFont)
    info "Configured font fallback: monospace -> Korean"

  info "Font loading complete",
    total = gFonts.len,
    monospace = gMonospaceFont.int,
    chinese = gChineseFont.int,
    japanese = gJapaneseFont.int,
    korean = gKoreanFont.int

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

proc getFontForText*(text: string, preferBold: bool = false): Font =
  ## Get the font handle for rendering text
  ## Returns Inter font (Regular or Bold), relies on NanoVG font fallback for CJK
  ## The text parameter is kept for API compatibility but not used for font selection
  if preferBold:
    if InterFontHandles[ifBold] != NoFont:
      return InterFontHandles[ifBold]
  else:
    if InterFontHandles[ifRegular] != NoFont:
      return InterFontHandles[ifRegular]

  # Fallback to monospace font if Inter not loaded
  if gMonospaceFont != NoFont:
    return gMonospaceFont

  return NoFont

proc getLatinFont*(preferBold: bool = false): Font =
  ## Get the Latin font handle directly (Inter Regular or Bold)
  if preferBold:
    return InterFontHandles[ifBold]
  return InterFontHandles[ifRegular]

proc getDefaultFont*(font: InterFont = ifRegular): Font =
  ## Get the default font (Inter)
  ## Can specify which Inter variant to use (Regular, Bold, etc.)
  return InterFontHandles[font]

proc getMonospaceFont*(): Font =
  if gMonospaceFont != NoFont: return gMonospaceFont
  return getDefaultFont()

proc hasFontLoaded*(): bool =
  gFonts.len > 0 or InterFontHandles[ifRegular] != NoFont
