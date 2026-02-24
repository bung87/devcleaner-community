# Directories to skip (avoid touching)
import std/[os]
import std/[parsecfg, streams]

const ProjectDir = currentSourcePath.parentDir.parentDir.parentDir
const NimbleFile = ProjectDir / "mac_dev_cleaner.nimble"
const NimbleContent = staticRead(NimbleFile)
const Version* = NimbleContent.newStringStream.loadConfig.getSectionValue("", "version")
const MetaFile = ProjectDir / "nimpacker" / "meta.nims"
const MetaContent = staticRead(MetaFile)
const Copyright* = MetaContent.newStringStream.loadConfig.getSectionValue("", "copyright")
const AppName* = MetaContent.newStringStream.loadConfig.getSectionValue("", "productName")

# Builtin config content - embedded at compile time
const BuiltinConfigFile* = ProjectDir / "config" / "builtin.scfg"
const BuiltinConfigContent* = staticRead(BuiltinConfigFile)

const SkipDirs* = [
  "~/Downloads",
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
  "~/Applications",
  "/Applications",
  # App containers - Reminders (avoid)
  "~/Library/Containers/com.apple.reminders",
  "~/Library/Containers/com.apple.calendar",
  "~/Library/Containers/com.apple.photolibrary",
  "~/Library/Containers",
  "~/Library/Group Containers",
  "~/Library/Calendars",
  "~/Library/Reminders",
  "~/Pictures",
  "~/Pictures/Photos Library.photoslibrary",
  # System directories - avoid touching entirely
  "/var/log",  # Unix-level system logs (kernel, system services)
  "/private/var/folders",  # macOS temp/sandbox cache (auto-managed)
  "/Library/logs",  # System application logs
  # User preferences - small settings files (not cache)
  "~/Library/Preferences",
  "~/Library/Caches",
  "~/Library/Application Support",
]
