import std/[os, strutils, times]
import ../[task, utils]

proc findNodeModules(dir: string, currentLevel: int, maxLevel: int, outDirs: var seq[string]) =
  let baseName = extractFilename(dir)

  if baseName in ["Documents", "Applications", "Desktop", "Movies", "Music", "Pictures", "Public"]:
    return

  if baseName.startsWith("."):
    return

  # Check if directory is older than 90 days
  try:
    let modTime = getFileInfo(dir).lastWriteTime
    let cutoffTime = getTime() - 90.days

    if baseName == "node_modules" and modTime < cutoffTime:
      outDirs.add(dir)
      return
  except:
    discard

  if currentLevel > maxLevel:
    return

  try:
    for kind, path in walkDir(dir):
      if kind == pcDir:
        let name = extractFilename(path)
        if not name.startsWith("."):
          if name == "node_modules":
            try:
              let modTime = getFileInfo(path).lastWriteTime
              let cutoffTime = getTime() - 90.days
              if modTime < cutoffTime:
                outDirs.add(path)
            except:
              discard
          else:
            findNodeModules(path, currentLevel + 1, maxLevel, outDirs)
  except:
    discard

type
  NodeTask* = ref object of Task

proc newNodeTask*(): NodeTask =
  result = NodeTask(
    app: "nodejs",
    cache: @[]
  )

proc nodeScanWorker(channel: ptr Channel[ScanMessage]) {.thread.} =
  ## Thread worker for Node.js scan
  var nodeModulesDirs: seq[string] = @[]
  findNodeModules(getHomeDir(), 0, 3, nodeModulesDirs)

  var total: int64 = 0

  for dir in nodeModulesDirs:
    let size = directorySizeSync(dir)
    if size > 0:
      total += size
      channel[].send(ScanMessage(
        app: "Node.js",
        dir: dir,
        size: size,
        isDone: false,
        total: 0
      ))

  channel[].send(ScanMessage(
    app: "Node.js",
    dir: "",
    size: 0,
    isDone: true,
    total: total
  ))

method scan*(task: NodeTask) =
  task.startAsync(nodeScanWorker, ttScan)
