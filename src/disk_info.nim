import std/[osproc, strutils]
import filesize

type
  DiskInfo* = object
    total*: int64
    free*: int64

proc getDiskSpaceInfo*(): DiskInfo =
  ## Get disk space information using macOS statfs
  when defined(macosx):
    # Use df command on macOS
    let (output, exitCode) = execCmdEx("df -k /")
    if exitCode == 0:
      let lines = output.splitLines()
      if lines.len >= 2:
        let parts = lines[1].splitWhitespace()
        if parts.len >= 4:
          try:
            let total = parseBiggestInt(parts[1]) * 1024  # Convert from KB to bytes
            let free = parseBiggestInt(parts[3]) * 1024
            return DiskInfo(total: total, free: free)
          except:
            discard
  
  # Fallback
  return DiskInfo(total: 0, free: 0)

proc formatDiskInfo*(info: DiskInfo): tuple[total, free: string] =
  result = (
    total: fileSizeHumanReadable(info.total),
    free: fileSizeHumanReadable(info.free)
  )
