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



type
  TaskType* = enum
    ttScan
    ttClean

  TaskStatus* = enum
    tsProcess
    tsDone
    tsProcessing

  TaskData* = object
    app*: string
    info*: string

  TaskState* = object
    app*: string
    status*: TaskStatus
    taskType*: TaskType
    total*: int64

  DirInfo* = object
    name*: string
    size*: int64

  TaskCallback* = proc(data: TaskData)
  StateCallback* = proc(state: TaskState)

  # Message kinds for channel communication
  MessageKind* = enum
    mkScan
    mkScanResult
    mkScanDone

  # Unified message type for async communication
  # All fields are always present, use 'kind' to determine which are valid
  Message* = object
    app*: string
    case kind*: MessageKind
    of mkScanResult:      
      
      dir*: string
      size*: int64
      
    of mkScanDone:

      total*: int64
    of mkScan:
      discard

type
  Task* = ref object of RootObj
    app*: string
    cache*: seq[tuple[dir: string, size: int64]]
    onTaskData*: TaskCallback
    onTaskState*: StateCallback
    onDirInfo*: proc(info: DirInfo)
    isScanning*: bool
    isCleaning*: bool
    channel*: ptr Channel[Message]
    thread*: Thread[ptr Channel[Message]]

proc newTask*(app: string): Task =
  result = Task(
    app: app,
    cache: @[],
    onTaskData: nil,
    onTaskState: nil,
    onDirInfo: nil,
    isScanning: false,
    isCleaning: false,
    channel: nil
  )

# Thread argument type for passing channel and config info
type
  ScanWorkerArg* = tuple[chan: ptr Channel[Message], configName: string, configType: ConfigType]

type
  ConfigTask* = ref object of Task
    projectConfig*: ProjectConfig
    configThread*: Thread[ScanWorkerArg]

proc newConfigTask*(config: ProjectConfig): ConfigTask =
  result = ConfigTask(
    app: config.name,
    projectConfig: config,
    cache: @[]
  )

