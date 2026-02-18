import std/os
import filesize, types
import chronicles

# -----------------------------------------------------------------------------
# Helper Procedures
# -----------------------------------------------------------------------------

proc toString*(info: DirInfo): string =
  result = info.name & " " & fileSizeHumanReadable(info.size)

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
      if task.onTaskState != nil:
        task.onTaskState(TaskState(
          app: task.app,
          status: tsDone,
          taskType: taskType,
          total: msg.total
        ))
      return true
    elif msg.kind == mkCleanDone:
      task.isCleaning = false
      if task.onTaskState != nil:
        task.onTaskState(TaskState(
          app: task.app,
          status: tsDone,
          taskType: ttClean,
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

proc cleanWorker(channel: ptr Channel[Message]) {.thread.} =
  ## Worker thread for async cleaning
  var msg: Message
  var total: int64 = 0
  var appName: string = ""
  
  while true:
    let recvResult = channel[].tryRecv()
    if not recvResult.dataAvailable:
      sleep(10)
      continue
    msg = recvResult.msg
    
    case msg.kind
    of mkScan:
      # Start signal, save app name
      appName = msg.app
      continue
    of mkScanResult:
      # Clean the directory
      try:
        if dirExists(msg.dir):
          removeDir(msg.dir)
          total += msg.size
      except CatchableError as e:
        debug "Failed to remove directory", dir = msg.dir, error = e.msg
    of mkCleanDone:
      # All directories processed
      break
    of mkScanDone:
      # Should not happen in clean worker
      discard
  
  # Send completion message
  var doneMsg = Message(kind: mkCleanDone, app: appName, total: total)
  channel[].send(doneMsg)

proc startCleanAsync*(task: Task) =
  ## Start async clean operation
  initChannel(task)
  task.isCleaning = true
  createThread(task.thread, cleanWorker, task.channel)
  
  # Send start signal with app name
  var startMsg = Message(kind: mkScan, app: task.app)
  task.channel[].send(startMsg)
  
  # Send all directories to clean
  for item in task.cache:
    var msg = Message(kind: mkScanResult, app: task.app, dir: item.dir, size: item.size)
    task.channel[].send(msg)
    
    # Small delay to prevent channel overflow
    if task.cache.len > 100:
      sleep(1)
  
  # Send completion signal
  var doneMsg = Message(kind: mkCleanDone, app: task.app, total: 0)
  task.channel[].send(doneMsg)
