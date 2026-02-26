## macOS utilities for MacDevCleaner
## Provides macOS-specific functionality using Darwin bindings

import std/os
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

proc playCompletionSound*() =
  ## Play the macOS "Hero" sound effect for scan completion
  ## Hero.aiff is a pleasant success/achievement sound
  let soundName = NSString.withUTF8String("Hero")
  let sound = NSSound.soundNamed(soundName)
  if sound != nil:
    discard sound.play()

proc hasFullDiskAccess*(): bool =
  ## Check if the app has Full Disk Access permission
  ## On macOS 10.14+, apps need FDA to access certain directories
  ## We detect this by trying to access a protected file
  ## Returns true if access is granted or not needed
  when not defined(macosx):
    return true
  
  # Try to open a file in a protected location
  # Using Safari's directory as a test case
  let testPath = getHomeDir() / "Library" / "Safari" / "Bookmarks.plist"
  
  # If the file doesn't exist, try another location
  if not fileExists(testPath):
    # Try to list the Safari directory itself
    let safariDir = getHomeDir() / "Library" / "Safari"
    if dirExists(safariDir):
      # Directory exists but we might not have access
      # Try to walk it - this will fail without FDA
      try:
        for kind, path in walkDir(safariDir):
          discard
        return true
      except CatchableError:
        return false
    else:
      # Safari directory doesn't exist, assume we have access
      # (user might not use Safari)
      return true
  
  # Try to open the file - this will fail without FDA
  try:
    let f = open(testPath, fmRead)
    f.close()
    return true
  except CatchableError:
    return false

proc showFullDiskAccessDialog*() =
  ## Show a dialog asking the user to grant Full Disk Access
  ## Opens System Settings to the Privacy & Security section
  let alert = NSAlert.alloc().init()
  if alert == nil:
    return
  
  alert.setMessageText(@"Full Disk Access Required")
  alert.setInformativeText(@"Mac Dev Cleaner needs Full Disk Access to scan your home directory for development cache files. Please grant access in System Settings > Privacy & Security > Full Disk Access.")
  alert.addButtonWithTitle(@"Open System Settings")
  alert.addButtonWithTitle(@"Cancel")
  
  let response = alert.runModal()
  if response == NSAlertFirstButtonReturn:
    # Open System Settings to Full Disk Access
    let url = NSURL.URLWithString(@"x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    if url != nil:
      discard NSWorkspace.sharedWorkspace().openURL(url)
  
  alert.release()
