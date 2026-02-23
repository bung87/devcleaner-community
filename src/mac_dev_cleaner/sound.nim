## Sound utilities for macOS using Darwin bindings
import darwin/objc/runtime
import darwin/[app_kit, foundation]

# NSSound class binding
type
  NSSound* = ptr object of NSObject

# NSSound class method - soundNamed: (using objc pragma)
proc soundNamed*(cls: typedesc[NSSound], name: NSString): NSSound {.objc: "soundNamed:".}

# NSSound instance method - play (using objc pragma)
proc play*(self: NSSound): BOOL {.objc: "play".}

proc playTrashSound*() =
  ## Play the macOS "Move to Trash" sound effect using NSSound
  ## Uses NSString.withUTF8String to properly create an NSString object
  let soundName = NSString.withUTF8String("Trash")
  let sound = NSSound.soundNamed(soundName)
  if sound != nil:
    discard sound.play()
