import std/[options, times]

type
  SearchType* = enum
    stStatic
    stRecursive
    stVirtualenv
    stRegex

  DynamicDir* = object
    base*: string
    subdir*: Option[string]
    pattern*: Option[string]

  SearchConfig* = object
    searchType*: SearchType
    base*: string
    maxDepth*: int
    skip*: seq[string]
    case kind*: SearchType
    of stStatic:
      staticDirs*: seq[string]
      dynamicDirs*: seq[DynamicDir]
    of stRecursive:
      recursiveTarget*: string
      recursiveMinAge*: Option[TimeInterval]
      recursiveSkipHidden*: bool
    of stVirtualenv:
      venvMarkers*: seq[string]
      venvSkipAtRoot*: seq[string]
      venvAllowHidden*: seq[string]
    of stRegex:
      regexPattern*: string
      regexSkipHiddenExcept*: seq[string]

  ConfigType* = enum
    ctProject
    ctSystem

  ProjectConfig* = object
    configType*: ConfigType
    name*: string
    icon*: string
    markers*: seq[string]
    targets*: seq[string]
    tool*: string
    toolBin*: string
    search*: Option[SearchConfig]

proc newProjectConfig*(name: string, configType: ConfigType = ctProject): ProjectConfig =
  result = ProjectConfig(
    configType: configType,
    name: name,
    icon: "",
    markers: @[],
    targets: @[],
    tool: "",
    toolBin: "",
    search: none(SearchConfig)
  )
