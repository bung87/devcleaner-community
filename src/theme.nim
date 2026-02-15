## Theme module for MacDevCleaner
## Handles dark mode detection and color theming

import pixie, std/strutils

when defined(macosx):
  import darwin/app_kit
  import darwin/foundation
  import darwin/objc/runtime

  # Dark mode detection types and procedures
  type
    NSAppearance* = ptr object of NSObject
    NSAppearanceName* = NSString

  proc currentAppearance*(self: NSApplication): NSAppearance {.objc: "effectiveAppearance".}
  proc name*(self: NSAppearance): NSAppearanceName {.objc: "name".}
  proc isEqualToString*(s1, s2: NSString): bool {.objc: "isEqualToString:".}

  proc isDarkMode*(): bool =
    ## Detect if macOS dark mode is enabled
    let app = NSApplication.sharedApplication()
    let appearance = app.currentAppearance()
    if appearance.isNil:
      return false
    let name = appearance.name()
    # Check if appearance name contains "Dark"
    let nameStr = $name
    return nameStr.contains("Dark")
else:
  proc isDarkMode*(): bool =
    ## Always return false for non-macOS platforms
    return false

# Theme color definitions
type
  ThemeColors* = object
    ## Complete color theme for the application
    # Background colors
    background*: Color
    listBackground*: Color
    rowBackground*: Color
    rowBackgroundAlt*: Color
    dialogBackground*: Color
    buttonBackground*: Color
    buttonBackgroundHover*: Color
    buttonBackgroundPressed*: Color
    # Text colors
    textPrimary*: Color
    textSecondary*: Color
    textMuted*: Color
    textInverse*: Color
    # Border colors
    border*: Color
    separator*: Color
    # Accent colors
    accent*: Color
    accentHover*: Color
    accentPressed*: Color
    # Overlay
    overlay*: Color

proc getLightTheme*(): ThemeColors =
  ## Get the light color theme
  result.background = color(1, 1, 1)
  result.listBackground = color(1, 1, 1)
  result.rowBackground = color(1, 1, 1, 0)
  result.rowBackgroundAlt = color(0.97, 0.97, 0.97, 0.5)
  result.dialogBackground = color(1, 1, 1)
  result.buttonBackground = color(0.95, 0.95, 0.97)
  result.buttonBackgroundHover = color(0.90, 0.90, 0.92)
  result.buttonBackgroundPressed = color(0.85, 0.85, 0.87)
  result.textPrimary = color(0.15, 0.15, 0.15)
  result.textSecondary = color(0.2, 0.2, 0.2)
  result.textMuted = color(0.5, 0.5, 0.5)
  result.textInverse = color(1, 1, 1)
  result.border = color(0.9, 0.9, 0.9)
  result.separator = color(0.93, 0.93, 0.93)
  result.accent = color(0.00, 0.48, 0.99)
  result.accentHover = color(0.10, 0.54, 1.00)
  result.accentPressed = color(0.00, 0.42, 0.90)
  result.overlay = color(0, 0, 0, 0.4)

proc getDarkTheme*(): ThemeColors =
  ## Get the dark color theme
  result.background = color(0.13, 0.13, 0.13)  # #212121
  result.listBackground = color(0.18, 0.18, 0.18)  # #2E2E2E
  result.rowBackground = color(0.18, 0.18, 0.18, 0)
  result.rowBackgroundAlt = color(0.22, 0.22, 0.22, 0.5)
  result.dialogBackground = color(0.22, 0.22, 0.22)  # #383838
  result.buttonBackground = color(0.28, 0.28, 0.28)
  result.buttonBackgroundHover = color(0.33, 0.33, 0.33)
  result.buttonBackgroundPressed = color(0.38, 0.38, 0.38)
  result.textPrimary = color(0.95, 0.95, 0.95)
  result.textSecondary = color(0.85, 0.85, 0.85)
  result.textMuted = color(0.55, 0.55, 0.55)
  result.textInverse = color(0.13, 0.13, 0.13)
  result.border = color(0.30, 0.30, 0.30)
  result.separator = color(0.25, 0.25, 0.25)
  result.accent = color(0.20, 0.60, 1.00)  # Brighter blue for dark mode
  result.accentHover = color(0.30, 0.65, 1.00)
  result.accentPressed = color(0.15, 0.55, 0.95)
  result.overlay = color(0, 0, 0, 0.6)

proc getCurrentTheme*(): ThemeColors =
  ## Get the appropriate theme based on system dark mode setting
  if isDarkMode():
    return getDarkTheme()
  else:
    return getLightTheme()
