import os, strutils, options
import config_types

let userHome* = getHomeDir()

proc shouldShowDirective*(config: ProjectConfig): bool =
  case config.configType
  of ctSystem:
    # System directives always show
    return true
  of ctProject:
    # Project directives: show if tool_bin exists (when specified)
    if config.toolBin.len > 0:
      return findExe(config.toolBin).len > 0
    # No tool_bin - show if has search config (for cache scanning)
    return config.search.isSome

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
  
  for path in walkDirRec(dir):
    if fileExists(path):
      try:
        result += getFileSize(path)
      except:
        discard

proc directorySizeSync*(dir: string): int64 =
  result = directorySize(dir)

proc filesInDirectoryWithDepth*(
  dir: string, 
  currentLevel: int, 
  maxLevel: int, 
  outDirs: var seq[string],
  skipDirs: seq[string] = @[]
) =
  let baseName = extractFilename(dir)
  
  if baseName in skipDirs or baseName.startsWith("."):
    return
  
  if baseName in ["Documents", "Applications", "Desktop", "Movies", "Music", "Pictures", "Public"]:
    return
  
  if currentLevel > maxLevel:
    return
  
  try:
    for kind, path in walkDir(dir):
      if kind == pcDir:
        let name = extractFilename(path)
        if not name.startsWith("."):
          outDirs.add(path)
          filesInDirectoryWithDepth(path, currentLevel + 1, maxLevel, outDirs, skipDirs)
  except:
    discard
