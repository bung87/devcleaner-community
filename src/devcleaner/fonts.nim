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

  FontWeight* = enum
    ## Font weight variants
    fwThin       = 100
    fwExtraLight = 200
    fwLight      = 300
    fwRegular    = 400
    fwMedium     = 500
    fwSemiBold   = 600
    fwBold       = 700
    fwExtraBold  = 800
    fwBlack      = 900

  FontStyle* = enum
    ## Font style variants
    fsNormal
    fsItalic

  FontError* = object of CatchableError

  # Internal: Inter font index mapping for .ttc file
  InterFontIndex = enum
    iiRegular                    = 0
    iiBlack                      = 1
    iiBlackItalic                = 2
    iiItalic                     = 3
    iiThin                       = 4
    iiThinItalic                 = 5
    iiLight                      = 6
    iiLightItalic                = 7
    iiExtraLight                 = 8
    iiExtraLightItalic           = 9
    iiMedium                     = 10
    iiMediumItalic               = 11
    iiSemiBold                   = 12
    iiSemiBoldItalic             = 13
    iiBold                       = 14
    iiBoldItalic                 = 15
    iiExtraBold                  = 16
    iiExtraBoldItalic            = 17

const
  # Map (weight, style) to Inter .ttc index
  InterWeightStyleMap: array[9, array[2, int]] = [
    # fwThin (ord = 0)
    [iiThin.ord, iiThinItalic.ord],
    # fwExtraLight (ord = 1)
    [iiExtraLight.ord, iiExtraLightItalic.ord],
    # fwLight (ord = 2)
    [iiLight.ord, iiLightItalic.ord],
    # fwRegular (ord = 3)
    [iiRegular.ord, iiItalic.ord],
    # fwMedium (ord = 4)
    [iiMedium.ord, iiMediumItalic.ord],
    # fwSemiBold (ord = 5)
    [iiSemiBold.ord, iiSemiBoldItalic.ord],
    # fwBold (ord = 6)
    [iiBold.ord, iiBoldItalic.ord],
    # fwExtraBold (ord = 7)
    [iiExtraBold.ord, iiExtraBoldItalic.ord],
    # fwBlack (ord = 8)
    [iiBlack.ord, iiBlackItalic.ord],
  ]

var
  # Font tables: category -> (weight, style) -> Font
  gFontTable*: Table[FontCategory, Table[(FontWeight, FontStyle), Font]] = initTable[FontCategory, Table[(FontWeight, FontStyle), Font]]()
  
  # Dynamic font loading cache
  gFontNameToHandle*: Table[string, Font] = initTable[string, Font]()  # PostScript name -> NVG Font
  gFontHandleToName*: Table[Font, string] = initTable[Font, string]()  # NVG Font -> PostScript name
  gDynamicFontsLoaded*: Table[string, bool] = initTable[string, bool]()  # Already dynamically loaded fonts

proc getFont*(category: FontCategory, weight: FontWeight = fwRegular, style: FontStyle = fsNormal): Font =
  ## Get font for category with specific weight and style
  if category notin gFontTable:
    raise newException(FontError, "Font not loaded for category: " & $category)
  let weightTable = gFontTable[category]
  let key = (weight, style)
  if key in weightTable:
    return weightTable[key]
  # Fallback to regular weight if specific weight not available
  if (fwRegular, style) in weightTable:
    return weightTable[(fwRegular, style)]
  # Fallback to any available font in this category
  for _, font in weightTable:
    return font
  raise newException(FontError, "No font available for category: " & $category)

proc getDefaultFont*(weight: FontWeight = fwRegular, style: FontStyle = fsNormal): Font =
  ## Get the default font (fcSansSerif) with specified weight and style
  return getFont(fcSansSerif, weight, style)

proc getMonospaceFont*(weight: FontWeight = fwRegular, style: FontStyle = fsNormal): Font =
  ## Get monospace font with specified weight and style
  return getFont(fcMonospace, weight, style)

proc hasFontLoaded*(): bool =
  result = gFontTable.len > 0

# Deprecated: kept for backward compatibility
proc getFontForCategory*(category: FontCategory): Font =
  ## Get regular font for category (deprecated, use getFont instead)
  return getFont(category, fwRegular, fsNormal)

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

proc initFontTableForCategory(category: FontCategory) =
  ## Initialize empty font table for a category
  if category notin gFontTable:
    gFontTable[category] = initTable[(FontWeight, FontStyle), Font]()

proc loadInterFonts(vg: NVGContext) =
  ## Load all Inter font variants from the bundled Inter.ttc collection
  ## Maps them to fcSansSerif with appropriate weights and styles
  let fontPath = getAppAssetsDir() / "fonts" / "Inter.ttc"
  
  initFontTableForCategory(fcSansSerif)
  
  # Use low()..high() to iterate over enum with custom values
  for weightOrd in ord(low(FontWeight))..ord(high(FontWeight)):
    for styleOrd in ord(low(FontStyle))..ord(high(FontStyle)):
      let weight = FontWeight(weightOrd)
      let style = FontStyle(styleOrd)
      let fontIndex = InterWeightStyleMap[weightOrd][styleOrd]
      let fontName = "inter-" & $weight & "-" & $style
      let handle = nvgCreateFontAtIndexC(cast[pointer](vg), fontName.cstring, fontPath.cstring, fontIndex.cint)
      if handle > 0:
        gFontTable[fcSansSerif][(weight, style)] = handle.Font
        gFontNameToHandle[fontName] = handle.Font
        gFontHandleToName[handle.Font] = fontName
        debug "Loaded Inter font", name = fontName, weight = $weight, style = $style, index = fontIndex
      else:
        warn "Failed to load Inter font", name = fontName, index = fontIndex

proc loadSystemFonts(vg: NVGContext, categories: set[FontCategory] = {fcSansSerif, fcMonospace}) =
  ## Load system fonts as fallback for categories not loaded by Inter
  ## Only loads regular weight, system fonts don't have easy weight selection
  let preferredLangs = getPreferredLanguages()
  defer: preferredLangs.release()

  let count = preferredLangs.len()
  if count == 0:
    raise newException(FontError, "No preferred languages found")

  # Load sans-serif font (only if Inter didn't load)
  if fcSansSerif in categories and fcSansSerif notin gFontTable:
    initFontTableForCategory(fcSansSerif)
    var sansFontLoaded = false
    var lastError: ref FontError = nil
    for i in 0 ..< count:
      let lang = preferredLangs[i]
      if lang.isNil:
        continue
      try:
        let font = loadUIFontForLanguage(vg, kCTFontUIFontSystem, lang)
        gFontTable[fcSansSerif][(fwRegular, fsNormal)] = font
        sansFontLoaded = true
        info "Loaded system sans-serif font", language = $lang
        break
      except FontError as e:
        lastError = e
    if not sansFontLoaded:
      raise newException(FontError, "Failed to load sans-serif font: " & lastError.msg)

  # Load monospace font
  if fcMonospace in categories:
    initFontTableForCategory(fcMonospace)
    var monoFontLoaded = false
    for i in 0 ..< count:
      let lang = preferredLangs[i]
      if lang.isNil:
        continue
      if (fwRegular, fsNormal) in gFontTable[fcMonospace]: break
      try:
        let font = loadUIFontForLanguage(vg, kCTFontUIFontUserFixedPitch, lang)
        gFontTable[fcMonospace][(fwRegular, fsNormal)] = font
        monoFontLoaded = true
        info "Loaded monospace font", language = $lang
        break
      except FontError:
        discard
    if not monoFontLoaded:
      raise newException(FontError, "Failed to load monospace font")

proc loadFonts*(vg: NVGContext) =
  ## Load all fonts - Inter for UI and system fonts for fallback
  loadInterFonts(vg)
  loadSystemFonts(vg)
  
  # Check what we loaded
  var sansLoaded = false
  var monoLoaded = false
  if fcSansSerif in gFontTable:
    sansLoaded = gFontTable[fcSansSerif].len > 0
  if fcMonospace in gFontTable:
    monoLoaded = gFontTable[fcMonospace].len > 0
  
  info "Font loading complete", 
    sansLoaded = sansLoaded,
    monoLoaded = monoLoaded,
    sansVariants = if fcSansSerif in gFontTable: gFontTable[fcSansSerif].len else: 0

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
