import std/options

type
  SearchType* = enum
    stStatic
    stRecursive
    stRegex

  DynamicDir* = object
    base*: string
    subdir*: Option[string]
    pattern*: Option[string]

  SearchConfig* = object
    searchType*: SearchType
    base*: string
    skipDirs*: seq[string]
    case kind*: SearchType
    of stStatic:
      staticDirs*: seq[string]
      dynamicDirs*: seq[DynamicDir]
    of stRecursive:
      recursiveTargets*: seq[string]
      recursiveMarkers*: seq[string]
      recursiveSkipHidden*: bool
      recursiveAllowHidden*: seq[string]
    of stRegex:
      regexPattern*: string
      regexSkipHiddenExcept*: seq[string]

  ConfigType* = enum
    ctProject
    ctSystem

  TaskConfig* = object
    configType*: ConfigType
    name*: string
    tool*: string
    bin*: string
    bins*: seq[string]  # Multiple binaries to check (any match will show the app)
    search*: Option[SearchConfig]

proc newTaskConfig*(name: string, configType: ConfigType = ctProject): TaskConfig =
  result = TaskConfig(
    configType: configType,
    name: name,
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
    name*: string
    info*: string

  TaskState* = object
    name*: string
    status*: TaskStatus
    taskType*: TaskType
    total*: int64
    duration*: float32  # Scanning/cleaning duration in seconds

  DirInfo* = object
    name*: string
    size*: int64
    lastAccessed*: string  # Formatted last accessed time
    projectDescription*: string  # AI-generated or extracted project description

  TaskCallback* = proc(data: TaskData)
  StateCallback* = proc(state: TaskState)

  # Message kinds for channel communication
  MessageKind* = enum
    mkScan
    mkScanResult
    mkScanDone
    mkCleanDone

  # Unified message type for async communication
  # All fields are always present, use 'kind' to determine which are valid
  Message* = object
    name*: string
    case kind*: MessageKind
    of mkScanResult:      
      dir*: string
      size*: int64
      lastAccessed*: string
      projectDescription*: string  # AI-generated or extracted project description
      
    of mkScanDone, mkCleanDone:

      total*: int64
      duration*: float32
    of mkScan:
      discard

# Thread argument type for passing channel and config info
type
  ScanWorkerArg* = tuple[chan: ptr Channel[Message], configName: string, configType: ConfigType]

type
  ScanProc* = proc(task: Task)
  CleanProc* = proc(task: Task)
  Task* = ref object of RootObj
    app*: string
    cache*: seq[DirInfo]
    onTaskData*: TaskCallback
    onTaskState*: StateCallback
    onDirInfo*: proc(info: DirInfo)
    isScanning*: bool
    isCleaning*: bool
    channel*: ptr Channel[Message]
    thread*: Thread[ptr Channel[Message]]
    taskConfig*: TaskConfig
    configThread*: Thread[ScanWorkerArg]
    scanProc*: ScanProc
    cleanProc*: CleanProc

proc newTask*(app: string): Task =
  result = Task(
    app: app,
  )

proc newTask*(config: TaskConfig): Task =
  result = Task(
    app: config.name,
    taskConfig: config,
  )

