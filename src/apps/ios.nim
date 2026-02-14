import std/os
import ../[task, utils]

type
  IosTask* = ref object of Task
    dirs*: seq[string]

proc newIosTask*(): IosTask =
  result = IosTask(
    app: "ios"
  )

  # Add simulator temp directories
  let simulatorDir = expandTilde("~/Library/Application Support/iPhone Simulator/")
  if dirExists(simulatorDir):
    for kind, path in walkDir(simulatorDir):
      if kind == pcDir:
        let tmpPath = path / "tmp"
        result.dirs.add(tmpPath)

proc iosScanWorker(channel: ptr Channel[ScanMessage]) {.thread.} =
  ## Thread worker for iOS scan
  var total: int64 = 0
  var dirs: seq[string] = @[
    "~/Library/Developer/Xcode/iOS DeviceSupport",
    "~/Library/Developer/Xcode/DerivedData"
  ]

  # Add simulator temp directories
  let simulatorDir = expandTilde("~/Library/Application Support/iPhone Simulator/")
  if dirExists(simulatorDir):
    for kind, path in walkDir(simulatorDir):
      if kind == pcDir:
        let tmpPath = path / "tmp"
        dirs.add(tmpPath)

  for dir in dirs:
    let expandedDir = expandTilde(dir)
    if dirExists(expandedDir):
      let size = directorySize(expandedDir)
      if size > 0:
        total += size
        channel[].send(ScanMessage(
          app: "iOS",
          dir: expandedDir,
          size: size,
          isDone: false,
          total: 0
        ))

  channel[].send(ScanMessage(
    app: "iOS",
    dir: "",
    size: 0,
    isDone: true,
    total: total
  ))

method scan*(task: IosTask) =
  task.startAsync(iosScanWorker, ttScan)
