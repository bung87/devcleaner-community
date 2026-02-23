## Trash utilities for macOS using Darwin bindings
import darwin/objc/runtime
import darwin/[app_kit, foundation]

# NSFileManager class binding for trash functionality
type
  NSFileManager* = ptr object of NSObject
  NSURL* = ptr object of NSObject

# NSFileManager class method - defaultManager
proc defaultManager*(cls: typedesc[NSFileManager]): NSFileManager {.objc: "defaultManager".}

# NSURL class method - fileURLWithPath:
proc fileURLWithPath*(cls: typedesc[NSURL], path: NSString): NSURL {.objc: "fileURLWithPath:".}

# NSFileManager instance method - trashItemAtURL:resultingItemURL:error:
proc trashItemAtURL*(self: NSFileManager, url: NSURL, resultingItemURL: pointer = nil, error: pointer = nil): BOOL {.objc: "trashItemAtURL:resultingItemURL:error:".}

proc moveToTrash*(path: string): bool =
  ## Move a file or directory to trash using NSFileManager
  ## Returns true if successful, false otherwise
  let fileManager = NSFileManager.defaultManager()
  if fileManager == nil:
    return false
  
  let url = NSURL.fileURLWithPath(NSString.withUTF8String(path))
  if url == nil:
    return false
  
  result = fileManager.trashItemAtURL(url)
