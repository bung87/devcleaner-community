## NSImageSymbolConfiguration bindings for macOS AppKit
## Based on https://developer.apple.com/documentation/appkit/nsimage/symbolconfiguration-swift.class

import darwin/objc/runtime
import darwin/foundation/[nsarray, nsstring]
import darwin/core_graphics/cggeometry
import darwin/app_kit/[nsimage, nscolor]

type
  NSImageSymbolConfiguration* = ptr object of NSObject
  
  NSImageSymbolScale* {.size: sizeof(NSInteger).} = enum
    NSImageSymbolScaleDefault = -1
    NSImageSymbolScaleSmall = 1
    NSImageSymbolScaleMedium = 2
    NSImageSymbolScaleLarge = 3

  NSImageSymbolWeight* = cfloat

const
  NSImageSymbolWeightUnspecified*: NSImageSymbolWeight = 0.0
  NSImageSymbolWeightUltraLight*: NSImageSymbolWeight = -0.8
  NSImageSymbolWeightThin*: NSImageSymbolWeight = -0.6
  NSImageSymbolWeightLight*: NSImageSymbolWeight = -0.4
  NSImageSymbolWeightRegular*: NSImageSymbolWeight = 0.0
  NSImageSymbolWeightMedium*: NSImageSymbolWeight = 0.23
  NSImageSymbolWeightSemibold*: NSImageSymbolWeight = 0.3
  NSImageSymbolWeightBold*: NSImageSymbolWeight = 0.4
  NSImageSymbolWeightHeavy*: NSImageSymbolWeight = 0.56
  NSImageSymbolWeightBlack*: NSImageSymbolWeight = 0.62

# ConfigurationWithPointSize
proc configurationWithPointSize*(class: typedesc[NSImageSymbolConfiguration], pointSize: CGFloat): NSImageSymbolConfiguration {.objc: "configurationWithPointSize:".}

# ConfigurationWithPointSizeAndWeight
proc configurationWithPointSize*(class: typedesc[NSImageSymbolConfiguration], pointSize: CGFloat, weight: NSImageSymbolWeight): NSImageSymbolConfiguration {.objc: "configurationWithPointSize:weight:".}

# ConfigurationWithTextStyle
proc configurationWithTextStyle*(class: typedesc[NSImageSymbolConfiguration], style: NSString): NSImageSymbolConfiguration {.objc: "configurationWithTextStyle:".}

# ConfigurationWithTextStyleAndScale
proc configurationWithTextStyle*(class: typedesc[NSImageSymbolConfiguration], style: NSString, scale: NSImageSymbolScale): NSImageSymbolConfiguration {.objc: "configurationWithTextStyle:scale:".}

# ConfigurationWithScale
proc configurationWithScale*(class: typedesc[NSImageSymbolConfiguration], scale: NSImageSymbolScale): NSImageSymbolConfiguration {.objc: "configurationWithScale:".}

# ApplyingConfiguration
proc configurationByApplyingConfiguration*(self: NSImageSymbolConfiguration, other: NSImageSymbolConfiguration): NSImageSymbolConfiguration {.objc: "configurationByApplyingConfiguration:".}

# ApplyingColor
proc configurationByApplyingColor*(self: NSImageSymbolConfiguration, color: NSColor): NSImageSymbolConfiguration {.objc: "configurationByApplyingColor:".}

# ApplyingColors (palette)
proc configurationByApplyingColors*(self: NSImageSymbolConfiguration, colors: NSArray[NSColor]): NSImageSymbolConfiguration {.objc: "configurationByApplyingColors:".}

# NSImage extension for symbol configuration
proc withSymbolConfiguration*(self: NSImage, configuration: NSImageSymbolConfiguration): NSImage {.objc: "imageWithSymbolConfiguration:".}
