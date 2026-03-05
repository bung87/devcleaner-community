## XPC Protocol Definition
## Defines the interface between main app and helper tool

import std/json

type
  HelperCommand* = enum
    hcScan    ## Request scan of a directory
    hcClean   ## Request deletion of specific paths
    hcStatus  ## Get helper status
  
  HelperResponse* = enum
    hrSuccess
    hrPermissionDenied
    hrPathNotFound
    hrError
  
  ScanRequest* = object
    path*: string
    recursive*: bool
  
  ScanResult* = object
    path*: string
    size*: int64
    lastAccessed*: string
  
  CleanRequest* = object
    paths*: seq[string]
    useTrash*: bool  ## true = move to trash, false = permanent delete
  
  CleanResult* = object
    path*: string
    success*: bool
    error*: string

# Serialization for XPC
proc toJson*(req: ScanRequest): JsonNode =
  result = %*{
    "path": req.path,
    "recursive": req.recursive
  }

proc toJson*(result: ScanResult): JsonNode =
  result = %*{
    "path": result.path,
    "size": result.size,
    "lastAccessed": result.lastAccessed
  }

proc toJson*(req: CleanRequest): JsonNode =
  result = %*{
    "paths": req.paths,
    "useTrash": req.useTrash
  }

proc parseScanRequest*(j: JsonNode): ScanRequest =
  result.path = j["path"].getStr()
  result.recursive = j["recursive"].getBool()

proc parseScanResult*(j: JsonNode): ScanResult =
  result.path = j["path"].getStr()
  result.size = j["size"].getBiggestInt()
  result.lastAccessed = j["lastAccessed"].getStr()
