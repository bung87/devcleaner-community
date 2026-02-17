import darwin/app_kit, darwin/foundation, darwin/objc/runtime

# Forward declarations for Objective-C runtime functions
proc objc_getClass(name: cstring): ID {.cdecl, importc, dynlib: "libobjc.dylib".}
proc objc_allocateClassPair(superclass: ID, name: cstring, extraBytes: csize_t): ObjcClass {.cdecl, importc, dynlib: "libobjc.dylib".}
proc objc_registerClassPair(cls: ObjcClass) {.cdecl, importc, dynlib: "libobjc.dylib".}
proc class_addMethod(cls: ObjcClass, name: SEL, imp: IMP, types: cstring): BOOL {.cdecl, importc, dynlib: "libobjc.dylib".}

# NSToolbar wrapper types
type
  NSToolbar* = distinct ID
  NSToolbarItem* = distinct ID

# NSToolbarDisplayMode enum
const
  NSToolbarDisplayModeDefault* = 0.NSInteger
  NSToolbarDisplayModeIconAndLabel* = 1.NSInteger
  NSToolbarDisplayModeIconOnly* = 2.NSInteger
  NSToolbarDisplayModeLabelOnly* = 3.NSInteger

# NSToolbarSizeMode enum
const
  NSToolbarSizeModeDefault* = 0.NSInteger
  NSToolbarSizeModeRegular* = 1.NSInteger
  NSToolbarSizeModeSmall* = 2.NSInteger

# NSToolbar class methods
proc alloc*(cls: typedesc[NSToolbar]): NSToolbar =
  let clsId = objc_getClass("NSToolbar")
  result = cast[NSToolbar](objc_msgSend(clsId, sel_registerName("alloc")))

proc initWithIdentifier*(self: NSToolbar, identifier: NSString): NSToolbar =
  let sel = sel_registerName("initWithIdentifier:")
  type ProcType = proc (self: ID, cmd: SEL, identifier: NSString): ID {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  result = cast[NSToolbar](fn(cast[ID](self), sel, identifier))

proc setDisplayMode*(self: NSToolbar, mode: NSInteger) =
  let sel = sel_registerName("setDisplayMode:")
  type ProcType = proc (self: ID, cmd: SEL, mode: NSInteger) {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  fn(cast[ID](self), sel, mode)

proc setSizeMode*(self: NSToolbar, mode: NSInteger) =
  let sel = sel_registerName("setSizeMode:")
  type ProcType = proc (self: ID, cmd: SEL, mode: NSInteger) {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  fn(cast[ID](self), sel, mode)

proc setDelegate*(self: NSToolbar, delegate: NSObject) =
  let sel = sel_registerName("setDelegate:")
  type ProcType = proc (self: ID, cmd: SEL, delegate: NSObject) {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  fn(cast[ID](self), sel, delegate)

proc setToolbar*(window: NSWindow, toolbar: NSToolbar) =
  let sel = sel_registerName("setToolbar:")
  type ProcType = proc (self: NSWindow, cmd: SEL, toolbar: NSToolbar) {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  fn(window, sel, toolbar)

# NSToolbarItem class methods
proc alloc*(cls: typedesc[NSToolbarItem]): NSToolbarItem =
  let clsId = objc_getClass("NSToolbarItem")
  result = cast[NSToolbarItem](objc_msgSend(clsId, sel_registerName("alloc")))

proc initWithItemIdentifier*(self: NSToolbarItem, identifier: NSString): NSToolbarItem =
  let sel = sel_registerName("initWithItemIdentifier:")
  type ProcType = proc (self: ID, cmd: SEL, identifier: NSString): ID {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  result = cast[NSToolbarItem](fn(cast[ID](self), sel, identifier))

proc setImage*(self: NSToolbarItem, image: NSImage) =
  let sel = sel_registerName("setImage:")
  type ProcType = proc (self: ID, cmd: SEL, image: NSImage) {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  fn(cast[ID](self), sel, image)

proc setTarget*(self: NSToolbarItem, target: NSObject) =
  let sel = sel_registerName("setTarget:")
  type ProcType = proc (self: ID, cmd: SEL, target: NSObject) {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  fn(cast[ID](self), sel, target)

proc setAction*(self: NSToolbarItem, action: SEL) =
  let sel = sel_registerName("setAction:")
  type ProcType = proc (self: ID, cmd: SEL, action: SEL) {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  fn(cast[ID](self), sel, action)

proc setToolTip*(self: NSToolbarItem, toolTip: NSString) =
  let sel = sel_registerName("setToolTip:")
  type ProcType = proc (self: ID, cmd: SEL, toolTip: NSString) {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  fn(cast[ID](self), sel, toolTip)

proc setLabel*(self: NSToolbarItem, label: NSString) =
  let sel = sel_registerName("setLabel:")
  type ProcType = proc (self: ID, cmd: SEL, label: NSString) {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  fn(cast[ID](self), sel, label)

proc setPaletteLabel*(self: NSToolbarItem, label: NSString) =
  let sel = sel_registerName("setPaletteLabel:")
  type ProcType = proc (self: ID, cmd: SEL, label: NSString) {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  fn(cast[ID](self), sel, label)

# NSImage class methods for SF Symbols
proc imageWithSystemSymbolName*(cls: typedesc[NSImage], name: NSString, accessibilityDescription: NSString): NSImage =
  let sel = sel_registerName("imageWithSystemSymbolName:accessibilityDescription:")
  let clsId = objc_getClass("NSImage")
  type ProcType = proc (self: ID, cmd: SEL, name: NSString, desc: NSString): NSImage {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  result = fn(clsId, sel, name, accessibilityDescription)

proc setTemplate*(self: NSImage, flag: BOOL) =
  let sel = sel_registerName("setTemplate:")
  type ProcType = proc (self: NSImage, cmd: SEL, flag: BOOL) {.cdecl.}
  let fn = cast[ProcType](objc_msgSend)
  fn(self, sel, flag)

# Toolbar delegate support
type
  ToolbarDelegate* = object of NSObject

var ToolbarDelegateClass: ObjcClass = nil
var toolbarDelegateInstance: NSObject = nil

# Forward declarations
proc toolbarAllowedItemIdentifiers(self: ToolbarDelegate, toolbar: NSToolbar): NSArray {.cdecl.}
proc toolbarDefaultItemIdentifiers(self: ToolbarDelegate, toolbar: NSToolbar): NSArray {.cdecl.}
proc toolbarItemForIdentifier(self: ToolbarDelegate, toolbar: NSToolbar, itemForItemIdentifier: NSString, willBeInsertedIntoToolbar: BOOL): NSToolbarItem {.cdecl.}

proc initToolbarDelegateClass*() =
  if ToolbarDelegateClass.isNil:
    ToolbarDelegateClass = objc_allocateClassPair(objc_getClass("NSObject"), "ToolbarDelegate", 0)
    
    discard class_addMethod(ToolbarDelegateClass, sel_registerName("toolbarAllowedItemIdentifiers:"), 
      cast[IMP](toolbarAllowedItemIdentifiers), "@@:@")
    discard class_addMethod(ToolbarDelegateClass, sel_registerName("toolbarDefaultItemIdentifiers:"),
      cast[IMP](toolbarDefaultItemIdentifiers), "@@:@")
    discard class_addMethod(ToolbarDelegateClass, sel_registerName("toolbar:itemForItemIdentifier:willBeInsertedIntoToolbar:"),
      cast[IMP](toolbarItemForIdentifier), "@@:@@B")
    
    objc_registerClassPair(ToolbarDelegateClass)
    toolbarDelegateInstance = cast[NSObject](objc_msgSend(objc_msgSend(ToolbarDelegateClass, sel_registerName("alloc")), sel_registerName("init")))

proc getToolbarDelegateInstance*(): NSObject =
  if toolbarDelegateInstance.isNil:
    initToolbarDelegateClass()
  result = toolbarDelegateInstance

# Default delegate implementations (can be overridden)
proc toolbarAllowedItemIdentifiers(self: ToolbarDelegate, toolbar: NSToolbar): NSArray {.cdecl.} =
  let arr = NSMutableArray.arrayWithCapacity(1)
  arr.addObject(NSString.withUTF8String("ScanButton"))
  result = arr

proc toolbarDefaultItemIdentifiers(self: ToolbarDelegate, toolbar: NSToolbar): NSArray {.cdecl.} =
  let arr = NSMutableArray.arrayWithCapacity(2)
  arr.addObject(NSString.withUTF8String("NSToolbarFlexibleSpaceItem"))
  arr.addObject(NSString.withUTF8String("ScanButton"))
  result = arr

# Global callback for toolbar actions
var toolbarActionCallback*: proc() = nil

# Toolbar action handler
proc toolbarActionHandler(self: ID, cmd: SEL, sender: ID) {.cdecl.} =
  if toolbarActionCallback != nil:
    toolbarActionCallback()

proc toolbarItemForIdentifier(self: ToolbarDelegate, toolbar: NSToolbar, itemForItemIdentifier: NSString, willBeInsertedIntoToolbar: BOOL): NSToolbarItem {.cdecl.} =
  let identifier = itemForItemIdentifier.UTF8String
  if identifier == "ScanButton":
    var item = NSToolbarItem.alloc().initWithItemIdentifier(itemForItemIdentifier)
    
    let image = NSImage.imageWithSystemSymbolName(
      NSString.withUTF8String("arrow.clockwise"),
      NSString.withUTF8String("Scan")
    )
    if not image.isNil:
      image.setTemplate(YES)
      item.setImage(image)
    
    item.setToolTip(NSString.withUTF8String("Scan All"))
    item.setLabel(NSString.withUTF8String("Scan"))
    item.setPaletteLabel(NSString.withUTF8String("Scan All"))
    item.setTarget(getToolbarDelegateInstance())
    item.setAction(sel_registerName("toolbarActionHandler:"))
    
    result = item
  else:
    result = cast[NSToolbarItem](nil)

# Convenience proc to create a toolbar with a scan button
proc createScanToolbar*(): NSToolbar =
  initToolbarDelegateClass()
  
  var toolbar = NSToolbar.alloc().initWithIdentifier(NSString.withUTF8String("MainToolbar"))
  toolbar.setDisplayMode(NSToolbarDisplayModeIconOnly)
  toolbar.setSizeMode(NSToolbarSizeModeSmall)
  toolbar.setDelegate(getToolbarDelegateInstance())
  
  result = toolbar
