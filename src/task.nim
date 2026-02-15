import std/os
import filesize, utils, types
import chronicles

# -----------------------------------------------------------------------------
# Helper Procedures
# -----------------------------------------------------------------------------

proc toString*(info: DirInfo): string =
  result = info.name & " " & fileSizeHumanReadable(info.size)

# -----------------------------------------------------------------------------
# DirsCleanTask - Simple directory cleaning task
# -----------------------------------------------------------------------------

type
  DirsCleanTask* = ref object
    dirs*: seq[string]
    skipDirs*: seq[string]
    cache*: seq[tuple[dir: string, size: int64]]
    onDirInfo*: proc(info: DirInfo)
    onStatus*: proc(status: TaskStatus)

proc newDirsCleanTask*(dirs: seq[string], skipDirs: seq[string] = @[]): DirsCleanTask =
  result = DirsCleanTask(
    dirs: dirs,
    skipDirs: skipDirs,
    cache: @[],
    onDirInfo: nil,
    onStatus: nil
  )

proc scan*(task: DirsCleanTask) =
  var total: int64 = 0

  for dir in task.dirs:
    let expandedDir = expandTilde(dir)
    if dirExists(expandedDir):
      let size = directorySize(expandedDir)
      if size > 0 and expandedDir notin task.skipDirs:
        total += size
        let info = DirInfo(name: expandedDir, size: size)
        task.cache.add((dir: expandedDir, size: size))
        if task.onDirInfo != nil:
          task.onDirInfo(info)

  if task.onStatus != nil:
    task.onStatus(tsDone)

# -----------------------------------------------------------------------------
# Task Base Methods
# -----------------------------------------------------------------------------

method scan*(task: Task) {.base.} =
  if task.scanProc != nil:
    task.scanProc(task)
  else:
    debug "ERROR: No scanProc set for task!", app = task.app

method recalculate*(task: Task) {.base.} =
  var total: int64 = 0
  for item in task.cache:
    total += item.size

  if task.onTaskData != nil:
    if total == 0:
      task.onTaskData(TaskData(app: task.app, info: "No cache found"))
    else:
      task.onTaskData(TaskData(app: task.app, info: fileSizeHumanReadable(total)))

  task.cache.setLen(0)

method clean*(task: Task) {.base.} =
  if task.cache.len == 0:
    if task.onTaskState != nil:
      task.onTaskState(TaskState(
        app: task.app,
        status: tsDone,
        taskType: ttClean,
        total: 0
      ))
    return

  for item in task.cache:
    try:
      removeDir(item.dir)
    except:
      discard

  if task.onTaskState != nil:
    task.onTaskState(TaskState(
      app: task.app,
      status: tsDone,
      taskType: ttClean,
      total: 0
    ))

  task.recalculate()

# -----------------------------------------------------------------------------
# Channel Management
# -----------------------------------------------------------------------------

proc initChannel*(task: Task) =
  if task.channel == nil:
    task.channel = cast[ptr Channel[Message]](alloc0(sizeof(Channel[Message])))
    task.channel[].open()

proc closeChannel*(task: Task) =
  if task.channel != nil:
    task.channel[].close()
    dealloc(task.channel)
    task.channel = nil

proc pollMessages*(task: Task, taskType: TaskType): bool =
  ## Polls for messages. Returns true if task is complete.
  result = false
  if task.channel == nil:
    return true

  var msg: Message
  while true:
    let recvResult = task.channel[].tryRecv()
    if not recvResult.dataAvailable:
      break
    msg = recvResult.msg
    if msg.kind == mkScanDone:
      if taskType == ttScan:
        task.isScanning = false
      else:
        task.isCleaning = false
      if task.onTaskState != nil:
        task.onTaskState(TaskState(
          app: task.app,
          status: tsDone,
          taskType: taskType,
          total: msg.total
        ))
      return true
    elif msg.kind == mkScanResult:
      debug "Received mkScanResult", dir = msg.dir, size = msg.size, hasOnDirInfo = task.onDirInfo != nil
      if taskType == ttScan:
        task.cache.add((dir: msg.dir, size: msg.size))
      if task.onTaskData != nil:
        task.onTaskData(TaskData(app: task.app, info: msg.dir & " " & fileSizeHumanReadable(msg.size)))
      if task.onDirInfo != nil:
        task.onDirInfo(DirInfo(name: msg.dir, size: msg.size))

# -----------------------------------------------------------------------------
# Threading Support
# -----------------------------------------------------------------------------

type
  ThreadProc* = proc(channel: ptr Channel[Message]) {.thread.}

proc startAsync*(task: Task, worker: ThreadProc, taskType: TaskType) =
  initChannel(task)
  if taskType == ttScan:
    task.isScanning = true
    task.cache.setLen(0)
  else:
    task.isCleaning = true
  createThread(task.thread, worker, task.channel)
