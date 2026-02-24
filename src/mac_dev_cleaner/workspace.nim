## NSWorkspace bindings for macOS
## Provides access to NSWorkspace for opening URLs

import darwin/objc/runtime
import darwin/[foundation, app_kit]

type NSWorkspace* = ptr object of NSObject

proc sharedWorkspace*(self: typedesc[NSWorkspace]): NSWorkspace {.objc: "sharedWorkspace".}
proc openURL*(self: NSWorkspace, url: NSURL): BOOL {.objc: "openURL:".}
