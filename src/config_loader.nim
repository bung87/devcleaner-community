import std/[strutils, os, times, options]
import scfg
import config_types

const builtinConfigPath* = currentSourcePath.parentDir / ".." / "config" / "builtin.scfg"

proc parseDuration*(s: string): Option[TimeInterval] =
  if s.len == 0:
    return none(TimeInterval)

  var numStr = ""
  var unitStr = ""

  for i, c in s:
    if c in {'0'..'9'}:
      numStr.add(c)
    else:
      unitStr = s[i..^1]
      break

  if numStr.len == 0:
    return none(TimeInterval)

  let num = parseInt(numStr)
  case unitStr
  of "d", "day", "days":
    result = some(num.days)
  of "h", "hour", "hours":
    result = some(num.hours)
  of "m", "min", "minute", "minutes":
    result = some(num.minutes)
  of "s", "sec", "second", "seconds":
    result = some(num.seconds)
  else:
    result = none(TimeInterval)

proc parseSearchType(s: string): SearchType =
  case s
  of "static": stStatic
  of "recursive": stRecursive
  of "virtualenv": stVirtualenv
  of "regex": stRegex
  else: stStatic

proc parseDynamicDir(directive: Directive): DynamicDir =
  var base = ""
  var subdir: Option[string] = none(string)
  var pattern: Option[string] = none(string)

  for child in directive.children:
    case child.name
    of "base":
      if child.params.len > 0:
        base = child.params[0]
    of "subdir":
      if child.params.len > 0:
        subdir = some(child.params[0])
    of "pattern":
      if child.params.len > 0:
        pattern = some(child.params[0])
    else: discard

  result = DynamicDir(base: base, subdir: subdir, pattern: pattern)

proc parseSearchConfigStatic(directive: Directive): SearchConfig =
  var base = ""
  var maxDepth = 3
  var skip: seq[string] = @[]
  var staticDirs: seq[string] = @[]
  var dynamicDirs: seq[DynamicDir] = @[]

  for child in directive.children:
    case child.name
    of "base":
      if child.params.len > 0:
        base = child.params[0]
    of "max_depth":
      if child.params.len > 0:
        maxDepth = parseInt(child.params[0])
    of "dirs":
      staticDirs = child.params
    of "skip":
      skip = child.params
    of "dynamic":
      dynamicDirs.add(parseDynamicDir(child))
    else: discard

  result = SearchConfig(
    kind: stStatic,
    searchType: stStatic,
    base: base,
    maxDepth: maxDepth,
    skip: skip,
    staticDirs: staticDirs,
    dynamicDirs: dynamicDirs
  )

proc parseSearchConfigRecursive(directive: Directive): SearchConfig =
  var base = ""
  var maxDepth = 3
  var skip: seq[string] = @[]
  var recursiveTarget = ""
  var recursiveMinAge: Option[TimeInterval] = none(TimeInterval)
  var recursiveSkipHidden = false

  for child in directive.children:
    case child.name
    of "base":
      if child.params.len > 0:
        base = child.params[0]
    of "max_depth":
      if child.params.len > 0:
        maxDepth = parseInt(child.params[0])
    of "target":
      if child.params.len > 0:
        recursiveTarget = child.params[0]
    of "min_age":
      if child.params.len > 0:
        recursiveMinAge = parseDuration(child.params[0])
    of "skip_hidden":
      if child.params.len > 0:
        recursiveSkipHidden = child.params[0] == "true"
    of "skip":
      skip = child.params
    else: discard

  result = SearchConfig(
    kind: stRecursive,
    searchType: stRecursive,
    base: base,
    maxDepth: maxDepth,
    skip: skip,
    recursiveTarget: recursiveTarget,
    recursiveMinAge: recursiveMinAge,
    recursiveSkipHidden: recursiveSkipHidden
  )

proc parseSearchConfigVirtualenv(directive: Directive): SearchConfig =
  var base = ""
  var maxDepth = 3
  var skip: seq[string] = @[]
  var venvMarkers: seq[string] = @[]
  var venvSkipAtRoot: seq[string] = @[]
  var venvAllowHidden: seq[string] = @[]

  for child in directive.children:
    case child.name
    of "base":
      if child.params.len > 0:
        base = child.params[0]
    of "max_depth":
      if child.params.len > 0:
        maxDepth = parseInt(child.params[0])
    of "markers":
      venvMarkers = child.params
    of "skip_at_root":
      venvSkipAtRoot = child.params
    of "allow_hidden":
      venvAllowHidden = child.params
    of "skip":
      skip = child.params
    else: discard

  result = SearchConfig(
    kind: stVirtualenv,
    searchType: stVirtualenv,
    base: base,
    maxDepth: maxDepth,
    skip: skip,
    venvMarkers: venvMarkers,
    venvSkipAtRoot: venvSkipAtRoot,
    venvAllowHidden: venvAllowHidden
  )

proc parseSearchConfigRegex(directive: Directive): SearchConfig =
  var base = ""
  var maxDepth = 3
  var skip: seq[string] = @[]
  var regexPattern = ""
  var regexSkipHiddenExcept: seq[string] = @[]

  for child in directive.children:
    case child.name
    of "base":
      if child.params.len > 0:
        base = child.params[0]
    of "max_depth":
      if child.params.len > 0:
        maxDepth = parseInt(child.params[0])
    of "pattern":
      if child.params.len > 0:
        regexPattern = child.params[0]
    of "skip_hidden_except":
      regexSkipHiddenExcept = child.params
    of "skip":
      skip = child.params
    else: discard

  result = SearchConfig(
    kind: stRegex,
    searchType: stRegex,
    base: base,
    maxDepth: maxDepth,
    skip: skip,
    regexPattern: regexPattern,
    regexSkipHiddenExcept: regexSkipHiddenExcept
  )

proc parseSearchConfig(directive: Directive): SearchConfig =
  var searchType = stStatic

  for child in directive.children:
    if child.name == "type" and child.params.len > 0:
      searchType = parseSearchType(child.params[0])
      break

  case searchType
  of stStatic:
    result = parseSearchConfigStatic(directive)
  of stRecursive:
    result = parseSearchConfigRecursive(directive)
  of stVirtualenv:
    result = parseSearchConfigVirtualenv(directive)
  of stRegex:
    result = parseSearchConfigRegex(directive)

proc parseProjectConfig(directive: Directive, configType: ConfigType = ctProject): ProjectConfig =
  result = newProjectConfig(
    if directive.params.len > 0: directive.params[0] else: "unknown",
    configType
  )

  for child in directive.children:
    case child.name
    of "icon":
      if child.params.len > 0:
        result.icon = child.params[0]
    of "markers":
      result.markers = child.params
    of "targets":
      result.targets = child.params
    of "tool":
      if child.params.len > 0:
        result.tool = child.params[0]
    of "tool_bin":
      if child.params.len > 0:
        result.toolBin = child.params[0]
    of "search":
      result.search = some(parseSearchConfig(child))
    else: discard

proc loadConfigFile*(path: string): seq[ProjectConfig] =
  result = @[]
  let directives = read_scfg(readFile(path))

  for directive in directives:
    case directive.name
    of "project":
      result.add(parseProjectConfig(directive, ctProject))
    of "system":
      result.add(parseProjectConfig(directive, ctSystem))

