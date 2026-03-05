## Extended NSOpenPanel bindings for MacDevCleaner
## Adds methods not exposed in the darwin package

import darwin/objc/runtime
import darwin/app_kit/nsopenpanel
import darwin/foundation/nsurl
import darwin/foundation/nsstring

proc setMessage*(self: NSOpenPanel, message: NSString) {.objc: "setMessage:".}
proc setPrompt*(self: NSOpenPanel, prompt: NSString) {.objc: "setPrompt:".}
proc setDirectoryURL*(self: NSOpenPanel, url: NSURL) {.objc: "setDirectoryURL:".}
proc runModal*(self: NSOpenPanel): int {.objc: "runModal", discardable.}
