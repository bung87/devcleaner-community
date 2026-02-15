import os, strutils, options
import types

when defined(macosx):
  import getattrlistbulk

let userHome* = getHomeDir()

proc shouldShowDirective*(config: TaskConfig): bool =
  case config.configType
  of ctSystem:
    # System directives always show
    return true
  of ctProject:
    # Project directives: show if bin exists (when specified)
    if config.bin.len > 0:
      return findExe(config.bin).len > 0
    # No bin - show if has search config (for cache scanning)
    # return config.search.isSome

proc filesInDirectory*(dir: string): seq[string] =
  result = @[]
  if dir.len == 0 or not dirExists(dir):
    return
  
  for kind, path in walkDir(dir):
    if kind == pcDir:
      result.add(path)

proc directorySize*(dir: string): int64 =
  result = 0
  if not dirExists(dir):
    return 0
  
  when defined(macosx):
    # Use getattrlistbulk for high-performance bulk metadata retrieval on macOS
    # This reduces syscalls from ~20,000 to ~12 for a directory with 10,000 files
    result = directorySizeBulk(dir)
  else:
    for path in walkDirRec(dir):
      if fileExists(path):
        try:
          result += getFileSize(path)
        except:
          discard

proc directorySizeSync*(dir: string): int64 =
  result = directorySize(dir)


