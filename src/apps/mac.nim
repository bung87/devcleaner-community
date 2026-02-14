import std/os
import ../[task, utils]

# Base directories to scan for cache (safe to clean)
# These are duplicated in newMacTask() and macScanWorker() because
# the thread worker cannot access object fields directly
const baseScanDirs = [
  "~/Library/Caches/",                    # User app cache (safe to clean)
  # macOS Developer folders (safe to clean)
  "~/Library/Developer/Xcode/DerivedData", # Xcode build products, indexes, logs
  "~/Library/Developer/Xcode/Archives",    # Xcode app archives (optional)
  "~/Library/Developer/CoreSimulator/Caches", # Simulator cache
  "~/Library/Caches/com.apple.dt.Xcode"    # Xcode app cache
]

# Directories to skip (avoid touching)
const skipDirsConst = [
  # System cache - System-wide cache shared by all users (avoid)
  "/Library/Caches/",
  # System logs - Diagnostic reports (keep for debugging)
  "/Library/logs/DiagnosticReports",
  "/Library/logs/CrashReporter",
  # System logs - Various system services (avoid touching)
  "/var/log/displaypolicy",
  "/var/log/powermanagement",
  "/var/log/asl",
  "/var/log/DiagnosticMessages",
  "/var/log/Bluetooth",
  "/var/log/cups",
  "/var/log/com.apple.wifivelocity",
  # User data - iCloud (never touch)
  "~/Library/Mobile Documents",
  # App containers - Reminders (avoid)
  "~/Library/Containers/com.apple.reminders",
  # System directories - avoid touching entirely
  "/var/log",  # Unix-level system logs (kernel, system services)
  "/private/var/folders",  # macOS temp/sandbox cache (auto-managed)
  "/Library/logs",  # System application logs
  # User preferences - small settings files (not cache)
  "~/Library/Preferences"
]

type
  MacTask* = ref object of Task
    dirs*: seq[string]

proc newMacTask*(): MacTask =
  result = MacTask(
    app: "Mac",
  )

proc macScanWorker(channel: ptr Channel[ScanMessage]) {.thread.} =
  ## Thread worker for Mac scan
  var total: int64 = 0
  var skipDirsSeq: seq[string] = @[]
  for skipDir in skipDirsConst:
    skipDirsSeq.add(expandTilde(skipDir))

  var dirs: seq[string] = @baseScanDirs  # Use shared constant

  # Add container caches (app sandbox cache folders)
  let containersDir = expandTilde("~/Library/Containers/")
  if dirExists(containersDir):
    for kind, path in walkDir(containersDir):
      if kind == pcDir:
        let cachePath = path / "Data/Library/Caches"
        dirs.add(cachePath)

  for dir in dirs:
    let expandedDir = expandTilde(dir)
    if dirExists(expandedDir):
      let size = directorySize(expandedDir)
      if size > 0 and expandedDir notin skipDirsSeq:
        total += size
        channel[].send(ScanMessage(
          app: "Mac",
          dir: expandedDir,
          size: size,
          isDone: false,
          total: 0
        ))

  channel[].send(ScanMessage(
    app: "Mac",
    dir: "",
    size: 0,
    isDone: true,
    total: total
  ))

method scan*(task: MacTask) =
  task.startAsync(macScanWorker, ttScan)
