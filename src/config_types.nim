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
      recursiveMinAge*: Option[Duration]
      recursiveSkipHidden*: bool
    of stVirtualenv:
      venvMarkers*: seq[string]
      venvSkipAtRoot*: seq[string]
      venvAllowHidden*: seq[string]
    of stRegex:
      regexPattern*: string
      regexSkipHiddenExcept*: seq[string]

  ProjectConfig* = object
    name*: string
    icon*: string
    markers*: seq[string]
    targets*: seq[string]
    tool*: string
    toolBin*: string
    search*: Option[SearchConfig]

proc newProjectConfig*(name: string): ProjectConfig =
  result = ProjectConfig(
    name: name,
    icon: "",
    markers: @[],
    targets: @[],
    tool: "",
    toolBin: "",
    search: none(SearchConfig)
  )
