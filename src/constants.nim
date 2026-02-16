# Directories to skip (avoid touching)

when defined(macosx):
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
    # System directories - avoid touching entirely
    "/var/log",  # Unix-level system logs (kernel, system services)
    "/private/var/folders",  # macOS temp/sandbox cache (auto-managed)
    "/Library/logs",  # System application logs
    # User preferences - small settings files (not cache)
    "~/Library/Preferences",
    "~/Library/Caches",
    "~/Library/Application Support",
    ]
elif defined(posix):
    const SkipDirs* = [
    # System cache - System-wide cache shared by all users (avoid)
    "/var/cache/",
    # System logs - Various system services (avoid touching)
    "/var/log/",
    # System directories - avoid touching entirely
    "/var/log",  # Unix-level system logs (kernel, system services)
    "/tmp",  # System temp directory
    "/run",  # Runtime variable data
    "/proc",  # Process information pseudo-filesystem
    "/sys",  # Kernel objects
    "/dev",  # Device files
    # User directories
    "~/.config",  # User configuration (not cache)
    "~/.local/share",  # User data (not cache)
    "~/.ssh",  # SSH keys and config
    "~/.gnupg"  # GPG keys
    ]
elif defined(windows):
    const SkipDirs* = [
    # Windows system directories
    r"C:\Windows\System32",
    r"C:\Windows\SysWOW64",
    r"C:\Windows\Temp",
    r"C:\ProgramData",
    # User system directories
    r"~\AppData\LocalLow",  # Low integrity level app data
    # System protected directories
    r"C:\Program Files",
    r"C:\Program Files (x86)",
    r"C:\$Recycle.Bin",
    r"C:\System Volume Information"
    ]
