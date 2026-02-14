import std/[os, strutils]
import nregex
import ../[task, utils]

proc findRvmCache(dir: string, currentLevel: int, maxLevel: int, outDirs: var seq[string], rvmCacheRe: Regex) =
  let baseName = extractFilename(dir)

  if baseName in ["Documents", "Applications", "Desktop", "Movies", "Music", "Pictures", "Public"]:
    return

  if baseName.startsWith(".") and baseName != ".rvm":
    return

  if dir.match(rvmCacheRe):
    outDirs.add(dir)
    return

  if currentLevel > maxLevel:
    return

  try:
    for kind, path in walkDir(dir):
      if kind == pcDir:
        let name = extractFilename(path)
        if not name.startsWith(".") or name == ".rvm":
          if path.match(rvmCacheRe):
            outDirs.add(path)
          else:
            findRvmCache(path, currentLevel + 1, maxLevel, outDirs, rvmCacheRe)
  except:
    discard

type
  RubyTask* = ref object of Task

proc newRubyTask*(): RubyTask =
  result = RubyTask(
    app: "ruby",
    cache: @[]
  )

proc rubyScanWorker(channel: ptr Channel[ScanMessage]) {.thread.} =
  ## Thread worker for Ruby scan
  var cacheDirs: seq[string] = @[]
  let rvmCacheReLocal = re"\.rvm/gems/ruby-(\d+\.\d+(?:\.\d+)?)/cache"
  findRvmCache(getHomeDir(), 0, 4, cacheDirs, rvmCacheReLocal)

  var total: int64 = 0

  for dir in cacheDirs:
    let size = directorySizeSync(dir)
    if size > 0:
      total += size
      channel[].send(ScanMessage(
        app: "Ruby",
        dir: dir,
        size: size,
        isDone: false,
        total: 0
      ))

  channel[].send(ScanMessage(
    app: "Ruby",
    dir: "",
    size: 0,
    isDone: true,
    total: total
  ))

method scan*(task: RubyTask) =
  task.startAsync(rubyScanWorker, ttScan)
