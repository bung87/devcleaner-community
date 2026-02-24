## macOS utilities for MacDevCleaner
## Provides macOS-specific functionality using Darwin bindings

import darwin/objc/runtime
import darwin/[app_kit, foundation]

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

proc playTrashSound*() =
  ## Play the macOS "Move to Trash" sound effect using NSSound
  ## Uses NSString.withUTF8String to properly create an NSString object
  let soundName = NSString.withUTF8String("Trash")
  let sound = NSSound.soundNamed(soundName)
  if sound != nil:
    discard sound.play()
