import std/[times]
import darwin/objc/[runtime]
import darwin / [app_kit, foundation]
import ./constants

proc createText(x,y,w,h: float; text: string; size:float): NSTextField =
  result = cast[NSTextField](NSTextField.alloc().initWithFrame(NSMakeRect(x, y, w, h)))
  result.setStringValue(@text)
  result.setEditable(NO)
  result.setBezeled(NO)
  result.setDrawsBackground(NO)
  result.setFont(NSFont.systemFontOfSize(size))

proc createAbout*(): NSWindow  =
  const mainWidth = 400.0
  const mainHeight = 300.0
  result = NSWindow.alloc().initWithContentRect(NSMakeRect(0, 0, mainWidth, mainHeight),
    cast[NSWindowStyleMask](NSWindowStyleMaskTitled or NSWindowStyleMaskClosable),
    NSBackingStoreBuffered,
    NO
  )
  result.setReleasedWhenClosed(NO)
  result.center()

  let mainView = NSView.alloc().initWithFrame(cast[NSRect](NSMakeRect(0, 0, mainWidth, mainHeight)))
  const logoSize = 120.0
  const textX = 150.0
  let rect = NSMakeRect(20.0, 150.0, logoSize, logoSize)
  let logoImageView = cast[NSImageView](NSImageView.alloc().initWithFrame(cast[NSRect](rect)))
  let imagePath = NSBundle.mainBundle.pathForResource(@"app", @"icns")
  let image = NSImage.alloc().initWithContentsOfFile(imagePath)
  let newSize = NSSize(width: logoSize, height: logoSize)
  image.setSize(newSize)
  logoImageView.setImage(image)
  logoImageView.setImageScaling(NSImageScaling.NSImageScaleAxesIndependently)

  mainView.addSubview(logoImageView)
  let descriptionField = createText(textX, 200.0, 280.0, 40.0, AppName, 24.0)
  let versionField = createText(textX, 160.0, 280.0, 40.0, "version: " & Version, 14.0)
  let copyrightField = createText(100.0, 10.0, 280.0, 40.0, Copyright, 12.0)
  mainView.addSubview(descriptionField)
  mainView.addSubview(versionField)
  mainView.addSubview(copyrightField)
  let contentView = result.contentView
  contentView.addSubview(mainView)

  result.makeKeyAndOrderFront(nil)
