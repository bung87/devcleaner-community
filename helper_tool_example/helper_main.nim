## Mac Dev Cleaner Helper Tool
## Runs outside Sandbox with full file system access
## Communicates with main app via XPC

import std/[os, strutils, json, times, osproc]
import chronicles
import ./helper_protocol

proc scanDirectory(path: string, recursive: bool): seq[ScanResult] =
  ## Scan directory and return file info
  ## This runs OUTSIDE Sandbox - can access any user file
  result = @[]
  
  if not dirExists(path):
    return result
  
  try:
    if recursive:
      for kind, filePath in walkDirRec(path):
        if kind == pcDir:
          let info = getFileInfo(filePath)
          result.add(ScanResult(
            path: filePath,
            size: info.size,
            lastAccessed: info.lastAccessTime.format("yyyy-MM-dd HH:mm:ss")
          ))
    else:
      for kind, filePath in walkDir(path):
        if kind == pcDir:
          let info = getFileInfo(filePath)
          result.add(ScanResult(
            path: filePath,
            size: info.size,
            lastAccessed: info.lastAccessTime.format("yyyy-MM-dd HH:mm:ss")
          ))
  except CatchableError as e:
    error "Scan failed", path = path, error = e.msg

proc moveToTrash(paths: seq[string]): seq[CleanResult] =
  ## Move files to trash using macOS API
  ## Requires osascript since we're not linked against AppKit
  result = @[]
  
  for path in paths:
    var res = CleanResult(path: path, success: false)
    
    try:
      # Use AppleScript to move to trash
      let script = """tell application "Finder" to delete POSIX file """ & 
                   quoteShell(path)
      let (output, exitCode) = execCmdEx("osascript -e " & quoteShell(script))
      
      if exitCode == 0:
        res.success = true
      else:
        res.error = output
    except CatchableError as e:
      res.error = e.msg
    
    result.add(res)

proc permanentDelete(paths: seq[string]): seq[CleanResult] =
  ## Permanently delete files (use with caution!)
  result = @[]
  
  for path in paths:
    var res = CleanResult(path: path, success: false)
    
    try:
      if fileExists(path):
        removeFile(path)
        res.success = true
      elif dirExists(path):
        removeDir(path)
        res.success = true
      else:
        res.error = "Path not found"
    except CatchableError as e:
      res.error = e.msg
    
    result.add(res)

# ============================================================================
# XPC Communication (simplified - actual implementation needs C/ObjC interop)
# ============================================================================

proc handleCommand(jsonCmd: string): string =
  ## Handle incoming command from main app
  try:
    let j = parseJson(jsonCmd)
    let cmd = parseEnum[HelperCommand](j["command"].getStr())
    
    case cmd
    of hcScan:
      let req = parseScanRequest(j["data"])
      let results = scanDirectory(req.path, req.recursive)
      
      var response = %*{
        "status": "ok",
        "results": results.mapIt(it.toJson())
      }
      result = $response
    
    of hcClean:
      let req = parseCleanRequest(j["data"])
      let results = if req.useTrash: 
                      moveToTrash(req.paths)
                    else: 
                      permanentDelete(req.paths)
      
      var response = %*{
        "status": "ok", 
        "results": results
      }
      result = $response
    
    of hcStatus:
      result = """{"status":"ok","version":"1.0.0"}"""
  
  except CatchableError as e:
    result = """{"status":"error","error":""" & escapeJson(e.msg) & """}"""

when isMainModule:
  ## Helper Tool entry point
  ## In real implementation, this would:
  ## 1. Set up XPC listener
  ## 2. Wait for connections from main app
  ## 3. Process commands
  
  info "Mac Dev Cleaner Helper started"
  info "Helper runs outside Sandbox - full file system access available"
  
  # Example usage (for testing)
  let testReq = ScanRequest(path: getHomeDir() / ".cache", recursive: true)
  let results = scanDirectory(testReq.path, testReq.recursive)
  
  info "Scan complete", path = testReq.path, items = results.len
  for r in results[0..<min(5, results.len)]:
    info "  Found", path = r.path, size = r.size
