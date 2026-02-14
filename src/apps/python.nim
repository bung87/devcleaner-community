import std/[os, strutils]
import ../[task, utils]

proc isVirtualenv(dir: string): bool =
  ## Check if a directory is a Python virtualenv
  ## by looking for key markers like bin/python, pyvenv.cfg, etc.
  if not dirExists(dir):
    return false
  
  # Check for common virtualenv markers
  let markers = [
    dir / "bin" / "python",
    dir / "bin" / "python3",
    dir / "Scripts" / "python.exe",
    dir / "pyvenv.cfg",
  ]
  
  for marker in markers:
    if fileExists(marker):
      return true
  
  return false

proc findVirtualenvs(dir: string, currentLevel: int, maxLevel: int, outDirs: var seq[string]) =
  ## Recursively find all virtualenv directories
  let baseName = extractFilename(dir)

  # Skip macOS system folders only at the home directory level (level 0)
  if currentLevel == 0 and baseName in ["Applications", "Desktop", "Movies", "Music", "Pictures", "Library"]:
    return

  # Check if this directory is a virtualenv
  if isVirtualenv(dir):
    outDirs.add(dir)
    return

  if currentLevel > maxLevel:
    return

  try:
    for kind, path in walkDir(dir):
      if kind == pcDir:
        let name = extractFilename(path)
        # Skip hidden directories except .venv and .env
        if name.startsWith(".") and name notin [".venv", ".env"]:
          continue
        findVirtualenvs(path, currentLevel + 1, maxLevel, outDirs)
  except:
    discard

type
  PythonTask* = ref object of Task

proc newPythonTask*(): PythonTask =
  result = PythonTask(
    app: "python",
    cache: @[]
  )

proc pythonScanWorker(channel: ptr Channel[ScanMessage]) {.thread.} =
  ## Thread worker for Python scan
  var virtualenvDirs: seq[string] = @[]
  findVirtualenvs(getHomeDir(), 0, 3, virtualenvDirs)

  var total: int64 = 0

  for dir in virtualenvDirs:
    try:
      let size = directorySizeSync(dir)
      if size > 0:
        total += size
        channel[].send(ScanMessage(
          app: "Python",
          dir: dir,
          size: size,
          isDone: false,
          total: 0
        ))
    except:
      discard

  channel[].send(ScanMessage(
    app: "Python",
    dir: "",
    size: 0,
    isDone: true,
    total: total
  ))

proc pythonCleanWorker(channel: ptr Channel[ScanMessage]) {.thread.} =
  ## Thread worker for Python clean
  var msg: ScanMessage
  var total: int64 = 0
  
  while true:
    let recvResult = channel[].tryRecv()
    if not recvResult.dataAvailable:
      sleep(10)
      continue
    msg = recvResult.msg
    if msg.isDone:
      break
    
    # Clean the directory
    try:
      if dirExists(msg.dir):
        removeDir(msg.dir)
        channel[].send(ScanMessage(
          app: "Python",
          dir: msg.dir,
          size: msg.size,
          isDone: false,
          total: 0
        ))
    except:
      discard
  
  channel[].send(ScanMessage(
    app: "Python",
    dir: "",
    size: 0,
    isDone: true,
    total: total
  ))

method scan*(task: PythonTask) =
  task.startAsync(pythonScanWorker, ttScan)

method clean*(task: PythonTask) =
  if task.cache.len == 0:
    if task.onTaskState != nil:
      task.onTaskState(TaskState(
        app: task.app,
        status: tsDone,
        taskType: ttClean,
        total: 0
      ))
    return
  
  # Start clean worker
  task.startAsync(pythonCleanWorker, ttClean)
  
  # Send directories to clean
  for item in task.cache:
    task.channel[].send(ScanMessage(
      app: "Python",
      dir: item.dir,
      size: item.size,
      isDone: false,
      total: 0
    ))
  
  # Send done signal
  task.channel[].send(ScanMessage(
    app: "Python",
    dir: "",
    size: 0,
    isDone: true,
    total: 0
  ))
