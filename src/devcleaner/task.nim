import std/os
import chronicles
import darwin/foundation
import ./[filesize, types, macos_utils]


method scan*(task: Task) {.base.} =
  if task.scanProc != nil:
    task.scanProc(task)
  else:
    error "No scanProc set for task", name = task.app

method recalculate*(task: Task) {.base.} =
  var total: int64 = 0
  for item in task.cache:
    total += item.size

  if task.onTaskData != nil:
    if total == 0:
      task.onTaskData(TaskData(name: task.app, info: "No cache found"))
    else:
      task.onTaskData(TaskData(name: task.app, info: fileSizeHumanReadable(total)))

  task.cache.setLen(0)

proc initChannel*(task: Task) =
  if task.channel == nil:
    task.channel = cast[ptr Channel[Message]](alloc0(sizeof(Channel[Message])))
    task.channel[].open()

proc closeChannel*(task: Task) =
  if task.channel != nil:
    task.channel[].close()
    dealloc(task.channel)
    task.channel = nil

proc pollMessages*(task: Task): bool =
  ## Polls for messages. Returns true if task is complete.
  result = false
  if task.channel == nil:
    return true

  while true:
    let recvResult = task.channel[].tryRecv()
    if not recvResult.dataAvailable:
      break

    let msg = recvResult.msg
    case msg.kind
    of mkScanDone:
      task.isScanning = false
      if task.onTaskState != nil:
        task.onTaskState(TaskState(
          name: task.app,
          status: tsDone,
          taskType: ttScan,
          total: msg.total,
          duration: msg.duration
        ))
      return true
    of mkCleanDone:
      task.isCleaning = false
      if task.onTaskState != nil:
        task.onTaskState(TaskState(
          name: task.app,
          status: tsDone,
          taskType: ttClean,
          total: msg.total,
          duration: msg.duration
        ))
      return true
    of mkCleanStart:
      # Internal signal, ignore in main thread
      discard
    of mkScanResult:
      if task.isScanning:
        task.cache.add(DirInfo(name: msg.dir, size: msg.size, lastAccessed: msg.lastAccessed))
      if task.onTaskData != nil:
        task.onTaskData(TaskData(name: task.app, info: msg.dir & " " & fileSizeHumanReadable(msg.size)))
      if task.onDirInfo != nil:
        task.onDirInfo(DirInfo(name: msg.dir, size: msg.size, lastAccessed: msg.lastAccessed))
    of mkScan:
      discard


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
      appName = msg.name
      continue
    of mkScanResult:
      # Clean the directory by moving to Trash
      try:
        if dirExists(msg.dir):
          when defined(macosx):
            # Use native NSFileManager binding to move to Trash
            if moveToTrash(msg.dir):
              total += msg.size
            else:
              debug "Failed to move to Trash", path = msg.dir
          else:
            # Fallback for non-macOS platforms
            removeDir(msg.dir)
            total += msg.size
      except CatchableError as e:
        error "Failed to remove directory", path = msg.dir, error = e.msg
    of mkCleanStart:
      # All directories sent, start cleaning
      break
    of mkCleanDone, mkScanDone:
      # Should not happen in clean worker
      discard
  
  # Send completion message
  var doneMsg = Message(kind: mkCleanDone, name: appName, total: total)
  channel[].send(doneMsg)

proc startCleanAsync*(task: Task) =
  ## Start async clean operation
  initChannel(task)
  task.isCleaning = true
  createThread(task.thread, cleanWorker, task.channel)
  
  # Send start signal with app name
  var startMsg = Message(kind: mkScan, name: task.app)
  task.channel[].send(startMsg)
  
  # Send all directories to clean
  for item in task.cache:
    var msg = Message(kind: mkScanResult, name: task.app, dir: item.name, size: item.size)
    task.channel[].send(msg)
    
    # # Small delay to prevent channel overflow
    # if task.cache.len > 100:
    #   sleep(1)
  
  # Send signal that all directories have been sent
  var doneSignal = Message(kind: mkCleanStart, name: task.app)
  task.channel[].send(doneSignal)
