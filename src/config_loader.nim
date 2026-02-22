import std/[os, options]
import scfg
import types

## Compile-time embedded config for distribution
## Falls back to filesystem path for development
const BuiltinConfigContent* = staticRead("../config/builtin.scfg")

## Path for development/testing (may not exist in release builds)
const ConfigPath* = currentSourcePath.parentDir / ".." / "config" / "builtin.scfg"

proc parseSearchType(s: string): SearchType =
  case s
  of "static": stStatic
  of "recursive": stRecursive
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
  var skipDirs: seq[string] = @[]
  var staticDirs: seq[string] = @[]
  var dynamicDirs: seq[DynamicDir] = @[]

  for child in directive.children:
    case child.name
    of "base":
      if child.params.len > 0:
        base = child.params[0]
    of "dirs":
      staticDirs = child.params
    of "skip_dirs":
      for param in child.params:
        skipDirs.add(expandTilde(param))
    of "dynamic":
      dynamicDirs.add(parseDynamicDir(child))
    else: discard

  result = SearchConfig(
    kind: stStatic,
    searchType: stStatic,
    base: base,
    skipDirs: skipDirs,
    staticDirs: staticDirs,
    dynamicDirs: dynamicDirs
  )

proc parseSearchConfigRecursive(directive: Directive): SearchConfig =
  var base = ""
  var skipDirs: seq[string] = @[]
  var recursiveTargets: seq[string] = @[]
  var recursiveMarkers: seq[string] = @[]
  var recursiveSkipHidden = false
  var recursiveAllowHidden: seq[string] = @[]

  for child in directive.children:
    case child.name
    of "base":
      if child.params.len > 0:
        base = child.params[0]
    of "target":
      # Single target
      if child.params.len > 0:
        recursiveTargets.add(child.params[0])
    of "targets":
      # Multiple targets
      for param in child.params:
        recursiveTargets.add(param)
    of "markers":
      recursiveMarkers = child.params
    of "skip_hidden":
      if child.params.len > 0:
        recursiveSkipHidden = child.params[0] == "true"
    of "allow_hidden":
      recursiveAllowHidden = child.params
    of "skip_dirs":
      for param in child.params:
        skipDirs.add(expandTilde(param))
    else: discard

  result = SearchConfig(
    kind: stRecursive,
    searchType: stRecursive,
    base: base,
    skipDirs: skipDirs,
    recursiveTargets: recursiveTargets,
    recursiveMarkers: recursiveMarkers,
    recursiveSkipHidden: recursiveSkipHidden,
    recursiveAllowHidden: recursiveAllowHidden
  )

proc parseSearchConfigRegex(directive: Directive): SearchConfig =
  var base = ""
  var skipDirs: seq[string] = @[]
  var regexPattern = ""
  var regexSkipHiddenExcept: seq[string] = @[]

  for child in directive.children:
    case child.name
    of "base":
      if child.params.len > 0:
        base = child.params[0]
    of "pattern":
      if child.params.len > 0:
        regexPattern = child.params[0]
    of "skip_hidden_except":
      regexSkipHiddenExcept = child.params
    of "skip_dirs":
      for param in child.params:
        skipDirs.add(expandTilde(param))
    else: discard

  result = SearchConfig(
    kind: stRegex,
    searchType: stRegex,
    base: base,
    skipDirs: skipDirs,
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
  of stRegex:
    result = parseSearchConfigRegex(directive)

proc parseTaskConfig(directive: Directive, configType: ConfigType = ctProject): TaskConfig =
  result = newTaskConfig(
    if directive.params.len > 0: directive.params[0] else: "unknown",
    configType
  )

  for child in directive.children:
    case child.name
    of "icon":
      if child.params.len > 0:
        result.icon = child.params[0]
    of "tool":
      if child.params.len > 0:
        result.tool = child.params[0]
    of "bin":
      if child.params.len > 0:
        result.bin = child.params[0]
    of "search":
      result.search = some(parseSearchConfig(child))
    else: discard

proc loadConfigFile*(path: string): seq[TaskConfig] =
  ## Load config from filesystem path (for development/testing)
  result = @[]
  let content = readFile(path)
  let directives = read_scfg(content)
  for directive in directives:
    case directive.name
    of "project":
      result.add(parseTaskConfig(directive, ctProject))
    of "system":
      result.add(parseTaskConfig(directive, ctSystem))

proc loadBuiltinConfig*(): seq[TaskConfig] =
  ## Load embedded built-in config (for release builds)
  result = @[]
  let directives = read_scfg(BuiltinConfigContent)

  for directive in directives:
    case directive.name
    of "project":
      result.add(parseTaskConfig(directive, ctProject))
    of "system":
      result.add(parseTaskConfig(directive, ctSystem))
