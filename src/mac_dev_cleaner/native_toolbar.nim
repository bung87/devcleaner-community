## Native NSToolbar integration for macOS
## @TODO: button has no hover effect https://stackoverflow.com/questions/62882972/macos-big-sur-new-toolbar-button-style
## https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/Toolbars/Tasks/SettingTBItemSize.html#//apple_ref/doc/uid/20000754
## https://developer.apple.com/documentation/appkit/nstoolbaritem/maxsize?language=objc
## Note: minSize/maxSize are deprecated in macOS 10.0–12.0
##
## 
import darwin/objc/runtime
import darwin/[app_kit, foundation]
import darwin/core_graphics/cggeometry
import ./disk_info
import ./nsstackview
# import ./nsimagesymbolconfiguration
import std/strformat

# Additional NSToolbarItem methods not in darwin package
# Deprecated in macOS 10.0–12.0
proc setMinSize*(self: NSToolbarItem, size: NSSize) {.objc: "setMinSize:", deprecated: "Deprecated in macOS 10.0–12.0".}
proc setMaxSize*(self: NSToolbarItem, size: NSSize) {.objc: "setMaxSize:", deprecated: "Deprecated in macOS 10.0–12.0".}
proc setView*(self: NSToolbarItem, view: NSView) {.objc: "setView:".}

# Additional NSButton methods not in darwin package
proc setImagePosition*(self: NSButton, position: NSInteger) {.objc: "setImagePosition:".}
proc setImageScaling*(self: NSButton, scaling: NSInteger) {.objc: "setImageScaling:".}

# NSView methods for display updates
proc setNeedsDisplay*(self: NSView, flag: BOOL) {.objc: "setNeedsDisplay:".}

# NSView setCursor method for hover effects
# proc setCursor*(self: NSView, cursor: NSCursor) {.objc: "setCursor:".}

# NSCursor class methods for predefined cursors
# proc pointingHandCursor*(self: typedesc[NSCursor]): NSCursor {.objc: "pointingHandCursor".}

var
  gScanCallback: pointer = nil
  gCleanCallback: pointer = nil
  gDelegateClass: ObjcClass = nil
  gDelegateInstance: NSObject = nil
  gScanButton: NSButton = nil  # Reference to scan button for dynamic updates
  gScanToolbarItem: NSToolbarItem = nil  # Keep toolbar item alive
  gToolbar: NSToolbar = nil  # Keep toolbar alive
  gTotalLabel: NSTextField = nil  # Reference to total disk space label
  gFreeLabel: NSTextField = nil   # Reference to free disk space label

# Toolbar action handlers
proc mdcScanActionHandler(self: ID, cmd: SEL, sender: ID) {.cdecl.} =
  if gScanCallback != nil:
    let cb = cast[proc() {.cdecl.}](gScanCallback)
    cb()

proc mdcCleanActionHandler(self: ID, cmd: SEL, sender: ID) {.cdecl.} =
  if gCleanCallback != nil:
    let cb = cast[proc() {.cdecl.}](gCleanCallback)
    cb()

# Toolbar delegate methods
proc mdcToolbarDefaultItemIdentifiers(self: ID, cmd: SEL, toolbar: ID): ID {.cdecl.} =
  # Return array of item identifiers: DiskInfo, FlexibleSpace, Scan
  let arr = mutableArrayWithCapacity[NSString](3)
  arr.add(@"DiskInfo")
  arr.add(@"NSToolbarFlexibleSpaceItem")
  arr.add(@"ScanButton")
  result = cast[ID](arr)

proc mdcToolbarAllowedItemIdentifiers(self: ID, cmd: SEL, toolbar: ID): ID {.cdecl.} =
  let arr = mutableArrayWithCapacity[NSString](3)
  arr.add(@"DiskInfo")
  arr.add(@"NSToolbarFlexibleSpaceItem")
  arr.add(@"ScanButton")
  result = cast[ID](arr)

proc mdcToolbarItemForItemIdentifier(self: ID, cmd: SEL, toolbar: ID,
                                   itemIdentifier: NSString,
                                   willBeInsertedIntoToolbar: BOOL): ID {.cdecl.} =
  let identifier = itemIdentifier.UTF8String

  if identifier == "ScanButton":
    let item = NSToolbarItem.alloc()
    discard item.initWithItemIdentifier(itemIdentifier)
    item.setEnabled(YES)
    
    # Create a button with system symbol icon
    let button = NSButton.alloc()
    discard button.initWithFrame(NSMakeRect(0, 0, 80, 32))

    # Set button style to textured rounded for toolbar appearance
    button.setBezelStyle(11.NSInteger)  # NSBezelStyleTexturedRounded = 11
    # Set button type to momentary push in
    button.setButtonType(NSButtonType.NSButtonTypeMomentaryLight)
    # button.setCursor(NSCursor.pointingHandCursor())
    # cast[NSView](button).
    # let trackingArea = NSTrackingArea.alloc()
    # discard trackingArea.initWithRect(button.bounds,
    #   NSTrackingAreaOptions.NSTrackingMouseEnteredAndExited or
    #   NSTrackingAreaOptions.NSTrackingActiveInKeyWindow,
    #   button, nil)
    # button.addTrackingArea(trackingArea)
    # Enable the button
    button.setEnabled(YES)

    # Set system symbol image
    let image = NSImage.imageWithSystemSymbolName(@"magnifyingglass", @"magnifyingglass")
    if not image.isNil:
      # image.setTemplate(YES)
      button.setImage(image)

    # Set button title
    button.setTitle(@"Scan")
    
    # Set image position to left (image left, text right) - NSImageLeft = 2
    button.setImagePosition(2.NSInteger)
    
    # Set image scaling - NSImageScaleProportionallyDown = 0
    button.setImageScaling(0.NSInteger)

    # Set target and action
    button.setTarget(gDelegateInstance)
    button.setAction(selector("mdcScanActionHandler:"))

    # Store reference to button for dynamic updates
    gScanButton = button
    gScanToolbarItem = item

    # Set the button as the toolbar item's view
    item.setView(button)

    # Set min/max size for the toolbar item
    item.setMinSize(NSSize(width: 80, height: 32))
    item.setMaxSize(NSSize(width: 120, height: 32))

    # Set tooltip and palette label
    item.setToolTip(@"Scan for dependencies and build caches")
    item.setPaletteLabel(@"Scan")

    result = cast[ID](item)

  elif identifier == "DiskInfo":
    # Create a custom view item for disk info with icon and stacked labels using NSStackView
    let item = NSToolbarItem.alloc()
    discard item.initWithItemIdentifier(itemIdentifier)

    # Use placeholder text initially - disk info will be updated after UI initialization
    let totalText = "Total: ..."
    let freeText = "Free: ..."

    # Layout constants
    const toolbarHeight = 44
    const imageSize = 32
    const gap = 4

    # Get label color for dark/light mode
    let colorClass = getClass("NSColor")
    let labelColor = objc_msgSend(colorClass, selector("labelColor"))

    # Create disk image view
    let imageView = NSImageView.alloc()
    discard imageView.initWithFrame(NSMakeRect(0, 0, imageSize, imageSize))

    let diskImage = NSImage.imageWithSystemSymbolName(@"internaldrive", itemIdentifier)
    if not diskImage.isNil:
      # Create symbol configuration for larger icon (32pt with large scale)
      let symbolConfig = NSImageSymbolConfiguration.configurationWithPointSize(CGFloat(28.0), NSImageSymbolWeightUnspecified)
      let configuredImage = diskImage.withSymbolConfiguration(symbolConfig)
      imageView.setImage(configuredImage)

    # Create Total label
    let totalLabel = NSTextField.alloc()
    discard totalLabel.initWithFrame(NSMakeRect(0, 0, 150, 14))
    totalLabel.setStringValue(@totalText)
    totalLabel.setFont(NSFont.systemFontOfSize(11))
    totalLabel.setTextColor(cast[NSColor](labelColor))
    totalLabel.setEditable(NO)
    totalLabel.setBezeled(NO)
    totalLabel.setDrawsBackground(NO)

    # Create Free label
    let freeLabel = NSTextField.alloc()
    discard freeLabel.initWithFrame(NSMakeRect(0, 0, 150, 14))
    freeLabel.setStringValue(@freeText)
    freeLabel.setFont(NSFont.systemFontOfSize(11))
    freeLabel.setTextColor(cast[NSColor](labelColor))
    freeLabel.setEditable(NO)
    freeLabel.setBezeled(NO)
    freeLabel.setDrawsBackground(NO)

    # Store references for later updates
    gTotalLabel = totalLabel
    gFreeLabel = freeLabel

    # Create vertical stack for labels (Total above Free)
    let labelStack = NSStackView.alloc()
    discard labelStack.initWithFrame(NSMakeRect(0, 0, 150, 30))
    labelStack.setOrientation(NSUserInterfaceLayoutOrientationVertical)
    labelStack.setSpacing(2)
    labelStack.setDistribution(NSStackViewDistributionFillEqually)
    labelStack.addView(totalLabel, NSStackViewGravityLeading)
    labelStack.addView(freeLabel, NSStackViewGravityLeading)

    # Create horizontal stack: ImageView + LabelStack
    let contentStack = NSStackView.alloc()
    discard contentStack.initWithFrame(NSMakeRect(0, 0, 200, toolbarHeight))
    contentStack.setOrientation(NSUserInterfaceLayoutOrientationHorizontal)
    contentStack.setSpacing(gap)
    contentStack.setDistribution(NSStackViewDistributionFill)
    contentStack.setAlignment(NSLayoutAttributeCenterY)
    contentStack.addView(imageView, NSStackViewGravityLeading)
    contentStack.addView(labelStack, NSStackViewGravityLeading)

    # Set the stack view on the toolbar item
    item.setView(contentStack)

    # Set label (visible in customization palette)
    item.setPaletteLabel(@"Disk Info")

    result = cast[ID](item)

  else:
    result = cast[ID](nil)

proc initToolbarDelegate() =
  if gDelegateClass.isNil:
    gDelegateClass = allocateClassPair(getClass("NSObject"), "MacDevCleanerToolbarDelegate", 0)

    # Add delegate methods
    discard addMethod(gDelegateClass, selector("toolbarDefaultItemIdentifiers:"),
      cast[IMP](mdcToolbarDefaultItemIdentifiers), "@@:@")
    discard addMethod(gDelegateClass, selector("toolbarAllowedItemIdentifiers:"),
      cast[IMP](mdcToolbarAllowedItemIdentifiers), "@@:@")
    discard addMethod(gDelegateClass, selector("toolbar:itemForItemIdentifier:willBeInsertedIntoToolbar:"),
      cast[IMP](mdcToolbarItemForItemIdentifier), "@@:@@B")
    discard addMethod(gDelegateClass, selector("mdcScanActionHandler:"),
      cast[IMP](mdcScanActionHandler), "v@:@")
    discard addMethod(gDelegateClass, selector("mdcCleanActionHandler:"),
      cast[IMP](mdcCleanActionHandler), "v@:@")

    registerClassPair(gDelegateClass)
    gDelegateInstance = cast[NSObject](objc_msgSend(objc_msgSend(gDelegateClass, selector("alloc")), selector("init")))

proc setupNativeToolbar*(glfwWindowHandle: pointer, onScan: pointer, onClean: pointer) =
  ## Setup native NSToolbar for the GLFW window

  gScanCallback = onScan
  gCleanCallback = onClean

  # Initialize the delegate class
  initToolbarDelegate()

  # Get the native NSWindow from GLFW
  let nsWindow = cast[NSObject](glfwWindowHandle)
  if nsWindow.isNil:
    return

  # Create toolbar using darwin NSToolbar type
  let toolbar = NSToolbar.alloc()
  discard toolbar.initWithIdentifier(@"MacDevCleanerToolbar")

  # Configure display mode and size mode using darwin constants
  toolbar.setDisplayMode(NSToolbarDisplayModeIconOnly)
  toolbar.setSizeMode(NSToolbarSizeModeRegular)

  # Set delegate
  toolbar.setDelegate(gDelegateInstance)

  # Store toolbar reference
  gToolbar = toolbar

  # Set the toolbar on the window
  type SetToolbarProc = proc(self: NSObject, cmd: SEL, toolbar: NSToolbar) {.cdecl.}
  let setToolbarP = cast[SetToolbarProc](objc_msgSend)
  setToolbarP(nsWindow, selector("setToolbar:"), toolbar)

type
  ToolbarButtonState* = enum
    tbsScan       # Show "Scan" with magnifyingglass icon
    tbsScanning   # Show "Scanning..." with progress icon
    tbsClean      # Show "Clean" with trash icon

proc updateToolbarButton*(state: ToolbarButtonState) =
  ## Update the toolbar scan button based on app state
  if gScanButton.isNil:
    return

  case state
  of tbsScan:
    let image = NSImage.imageWithSystemSymbolName(@"magnifyingglass", @"magnifyingglass")
    if not image.isNil:
      gScanButton.setImage(image)
    gScanButton.setTitle(@"Scan")
  of tbsScanning:
    let image = NSImage.imageWithSystemSymbolName(@"rays", @"rays")
    if not image.isNil:
      gScanButton.setImage(image)
    gScanButton.setTitle(@"Scanning...")
  of tbsClean:
    let image = NSImage.imageWithSystemSymbolName(@"xmark.bin", @"xmark.bin")
    if not image.isNil:
      gScanButton.setImage(image)
    gScanButton.setTitle(@"Clean")
    gScanButton.setNeedsDisplay(YES)

proc updateDiskInfoLabels*() =
  ## Update the disk info labels with actual disk space information
  ## Call this after UI initialization to display real values
  if gTotalLabel.isNil or gFreeLabel.isNil:
    return

  let diskInfo = getDiskSpaceInfo()
  let formatted = formatDiskInfo(diskInfo)
  let totalText = &"Total: {formatted.total}"
  let freeText = &"Free: {formatted.free}"

  gTotalLabel.setStringValue(@totalText)
  gFreeLabel.setStringValue(@freeText)
