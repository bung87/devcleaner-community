## Font loading utilities for GLFW + NanoVG
## Refactored based on bookmarkey's font system

import std/[os, strutils, unicode, tables]
import chronicles
import nanovg
import darwin/objc/runtime
import darwin/[foundation, app_kit]
import darwin/core_foundation/[cfbase, cfstring, cfarray, cfdictionary]
import darwin/core_text
import ./utils

# Direct C function import to avoid Nim wrapper recursion bug
proc nvgCreateFontAtIndexC(ctx: pointer, name: cstring, filename: cstring, fontIndex: cint): cint {.cdecl, importc: "nvgCreateFontAtIndex".}

type
  FontCategory* = enum
    fcSansSerif
    fcMonospace

  FontError* = object of CatchableError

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
  gFontTable*: Table[FontCategory, Font] = initTable[FontCategory, Font]()
  InterFontHandles: array[InterFont, Font]
  
  # Dynamic font loading cache
  gFontNameToHandle*: Table[string, Font] = initTable[string, Font]()  # PostScript name -> NVG Font
  gFontHandleToName*: Table[Font, string] = initTable[Font, string]()  # NVG Font -> PostScript name
  gDynamicFontsLoaded*: Table[string, bool] = initTable[string, bool]()  # Already dynamically loaded fonts

proc getFontForCategory*(category: FontCategory): Font =
  if category notin gFontTable:
    raise newException(FontError, "Font not loaded for category: " & $category)
  result = gFontTable[category]

proc getDefaultFont*(font: InterFont = ifRegular): Font =
  ## Get the default font (Inter)
  ## Can specify which Inter variant to use (Regular, Bold, etc.)
  if InterFontHandles[font] != NoFont:
    return InterFontHandles[font]
  return getFontForCategory(fcSansSerif)

proc getMonospaceFont*(): Font =
  if fcMonospace in gFontTable:
    return gFontTable[fcMonospace]
  return getDefaultFont()

proc hasFontLoaded*(): bool =
  result = gFontTable.len > 0 or InterFontHandles[ifRegular] != NoFont

proc getFontPathFromCTFont(ctFont: CTFont): string =
  if ctFont.isNil:
    raise newException(FontError, "CTFont is nil")

  let descriptor = copyFontDescriptor(ctFont)
  if descriptor.isNil:
    raise newException(FontError, "Failed to copy font descriptor")
  defer: descriptor.release()

  let urlRef = copyAttribute(descriptor, kCTFontURLAttribute)
  if urlRef.isNil:
    raise newException(FontError, "Failed to get font URL attribute")
  defer: urlRef.release()

  let url = cast[NSURL](urlRef)
  let path = url.fileSystemRepresentation()

  result = $path
  if result.len == 0:
    raise newException(FontError, "Font path is empty")

proc CFLocaleCopyPreferredLanguages(): CFArray[CFString] {.importc.}

# Font index mapping for known .ttc files
const TTCFontIndexMap* = {
  "STSongti-SC-Regular": 6,  # Songti.ttc index 6
  "STSongti-SC-Bold": 1,
  "STSongti-SC-Black": 0,
  "STSongti-SC-Light": 3,
  "STSongti-TC-Regular": 7,
  "STSongti-TC-Bold": 2,
  "STSongti-TC-Light": 5,
  "STSong": 4,
}.toTable()

proc loadFontFromFile(vg: NVGContext, ctFont: CTFont, fontName: string): Font =
  let path = getFontPathFromCTFont(ctFont)
  
  # Check if it's a TrueType Collection (.ttc) file
  if path.endsWith(".ttc"):
    # For .ttc files, use the known index mapping
    let index = TTCFontIndexMap.getOrDefault(fontName, 0)
    # Use direct C function call to avoid Nim wrapper recursion bug
    let handle = nvgCreateFontAtIndexC(cast[pointer](vg), fontName.cstring, path.cstring, index.cint)
    if handle <= 0:
      raise newException(FontError, "Failed to create font from TTC: " & fontName & " at index " & $index)
    result = handle.Font
  else:
    let handle = vg.createFont(fontName, path)
    if handle.int <= 0:
      raise newException(FontError, "Failed to create font: " & fontName)
    result = handle

proc getCTFontForLanguage(uiType: CTFontUIFontType, language: CFString): CTFont =
  result = CTFontCreateUIFontForLanguage(uiType, 12.0, language)
  if result.isNil:
    let langStr = if language.isNil: "nil" else: $language
    raise newException(FontError, "CTFontCreateUIFontForLanguage returned nil for language: " & langStr)

proc loadUIFontForLanguage(vg: NVGContext, uiType: CTFontUIFontType, language: CFString): Font =
  let ctFont = getCTFontForLanguage(uiType, language)
  defer: ctFont.release()

  let psName = ctFont.copyPostScriptName()
  if psName.isNil:
    let langStr = if language.isNil: "nil" else: $language
    raise newException(FontError, "Failed to get PostScript name for language: " & langStr)
  defer: psName.release()

  let fontName = $psName
  
  # Check if already loaded
  if fontName in gFontNameToHandle:
    return gFontNameToHandle[fontName]
  
  result = loadFontFromFile(vg, ctFont, fontName)
  
  # Fill font mapping table for dynamic font loading
  gFontNameToHandle[fontName] = result
  gFontHandleToName[result] = fontName

proc getPreferredLanguages(): CFArray[CFString] =
  result = CFLocaleCopyPreferredLanguages()
  if result.isNil:
    raise newException(FontError, "CFLocaleCopyPreferredLanguages returned nil")

proc loadSystemFonts*(vg: NVGContext, categories: set[FontCategory] = {fcSansSerif, fcMonospace}) =
  ## Load system fonts for sans-serif and monospace categories
  let preferredLangs = getPreferredLanguages()
  defer: preferredLangs.release()

  let count = preferredLangs.len()
  if count == 0:
    raise newException(FontError, "No preferred languages found")

  # Load sans-serif font
  if fcSansSerif in categories:
    var sansFontLoaded = false
    var lastError: ref FontError = nil
    for i in 0 ..< count:
      let lang = preferredLangs[i]
      if lang.isNil:
        continue
      if fcSansSerif in gFontTable: break
      try:
        gFontTable[fcSansSerif] = loadUIFontForLanguage(vg, kCTFontUIFontSystem, lang)
        sansFontLoaded = true
        info "Loaded sans-serif font", language = $lang
        break
      except FontError as e:
        lastError = e
    if not sansFontLoaded:
      raise newException(FontError, "Failed to load sans-serif font: " & lastError.msg)

  # Load monospace font
  if fcMonospace in categories:
    var monoFontLoaded = false
    for i in 0 ..< count:
      let lang = preferredLangs[i]
      if lang.isNil:
        continue
      if fcMonospace in gFontTable: break
      try:
        gFontTable[fcMonospace] = loadUIFontForLanguage(vg, kCTFontUIFontUserFixedPitch, lang)
        monoFontLoaded = true
        info "Loaded monospace font", language = $lang
        break
      except FontError:
        discard
    if not monoFontLoaded:
      raise newException(FontError, "Failed to load monospace font")

proc loadInterFonts(vg: NVGContext) =
  ## Load all Inter font variants from the bundled Inter.ttc collection
  let fontPath = getAppAssetsDir() / "fonts" / "Inter.ttc"
  
  for font in InterFont:
    let fontIndex = font.ord
    let fontName = InterFontNames[font]
    let handle = nvgCreateFontAtIndexC(cast[pointer](vg), fontName.cstring, fontPath.cstring, fontIndex.cint)
    if handle > 0:
      InterFontHandles[font] = handle.Font
      # Also add to dynamic font mapping
      gFontNameToHandle[fontName] = handle.Font
      gFontHandleToName[handle.Font] = fontName
      debug "Loaded Inter font", name = fontName, index = fontIndex
    else:
      warn "Failed to load Inter font", name = fontName, index = fontIndex

proc loadFonts*(vg: NVGContext) =
  ## Load all fonts - Inter for UI and system fonts for fallback
  loadInterFonts(vg)
  loadSystemFonts(vg)
  info "Font loading complete", 
    interLoaded = InterFontHandles[ifRegular] != NoFont,
    sansLoaded = fcSansSerif in gFontTable,
    monoLoaded = fcMonospace in gFontTable

# Dynamic font loading
proc CTFontCreateForString*(currentFont: CTFont, str: CFString, range: CFRange): CTFont {.importc.}

proc loadDynamicFont*(vg: NVGContext, ctFont: CTFont): Font =
  ## Dynamically load font using PostScript name as unique identifier
  let psName = ctFont.copyPostScriptName()
  if psName.isNil:
    raise newException(FontError, "Failed to get PostScript name for dynamic font")
  defer: psName.release()
  
  let fontName = $psName
  
  # Check if already loaded
  if fontName in gFontNameToHandle:
    return gFontNameToHandle[fontName]
  
  # Load font
  result = loadFontFromFile(vg, ctFont, fontName)
  
  # Cache
  gFontNameToHandle[fontName] = result
  gFontHandleToName[result] = fontName
  gDynamicFontsLoaded[fontName] = true
  
  info "Dynamically loaded font", name = fontName

proc CTFontCreateWithName*(name: CFString, size: cdouble, matrix: pointer): CTFont {.importc.}

proc getFontForString*(vg: NVGContext, baseFont: Font, str: string): Font =
  ## Get font capable of rendering the string, dynamically loading if necessary
  ## Returns font handle, returns baseFont if it can render the string
  
  # Get baseFont's font name
  if baseFont notin gFontHandleToName:
    return baseFont
  
  let baseFontName = gFontHandleToName[baseFont]
  
  # Check if string contains non-ASCII characters (e.g., Chinese)
  var hasNonAscii = false
  for r in str.runes:
    if r.int > 127:
      hasNonAscii = true
      break
  
  # Create CFString
  let cfStr = CFStringCreate(str)
  if cfStr.isNil:
    return baseFont
  defer: cfStr.release()
  
  # Get baseFont's CTFont
  # For system fonts (starting with "."), use UI API to avoid CoreText warnings
  let baseCTFont = if baseFontName.startsWith("."):
    CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 12.0, nil)
  else:
    let baseFontNameCF = CFStringCreate(baseFontName)
    if baseFontNameCF.isNil:
      return baseFont
    defer: baseFontNameCF.release()
    CTFontCreateWithName(baseFontNameCF, 12.0, nil)
  
  if baseCTFont.isNil:
    return baseFont
  defer: baseCTFont.release()
  
  # Use CTFontCreateForString to find suitable font
  # Note: CFRange uses UTF-16 encoding units, not byte count
  let ctFont = CTFontCreateForString(baseCTFont, cfStr, CFRangeMake(0, str.runeLen.cint))
  if ctFont.isNil:
    return baseFont
  defer: ctFont.release()
  
  # Get found font name
  let foundPsName = ctFont.copyPostScriptName()
  if foundPsName.isNil:
    return baseFont
  defer: foundPsName.release()
  
  let foundFontName = $foundPsName
  
  # If it's baseFont, return directly
  if foundFontName == baseFontName:
    # If string contains non-ASCII characters but returns system font,
    # CTFontCreateForString didn't find a more suitable font
    # Try loading Chinese font directly
    if hasNonAscii and baseFontName.startsWith("."):
      let zhLang = CFStringCreate("zh-Hans")
      if zhLang.isNil:
        return baseFont
      defer: zhLang.release()
      let zhFont = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 12.0, zhLang)
      if zhFont.isNil:
        return baseFont
      defer: zhFont.release()
      try:
        result = loadDynamicFont(vg, zhFont)
        return result
      except FontError:
        discard
    return baseFont
  
  # Dynamically load and return
  try:
    result = loadDynamicFont(vg, ctFont)
  except FontError:
    result = baseFont
