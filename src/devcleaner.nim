import std/os
import chronicles
import devcleaner/[constants, ui, path_env, discord_rpc, user_prefs]

proc getLogDirectory(): string =
  ## Get the log directory (standard location, no Sandbox)
  when defined(macosx):
    result = getHomeDir() / "Library" / "Logs" / AppName
  else:
    result = getHomeDir() / ".devcleaner" / "logs"

proc main() =
  let logDir = getLogDirectory()
  createDir(logDir)
  let logFile = logDir / "devcleaner.log"

  # Try to open log file, but don't crash if Sandbox prevents it
  try:
    if not defaultChroniclesStream.output.open(logFile, fmAppend):
      # Fallback to stderr if file logging fails
      stderr.writeLine("Warning: Could not open log file: " & logFile)
  except CatchableError as e:
    stderr.writeLine("Warning: Could not initialize logging: " & e.msg)

  # Setup PATH before anything else
  setupPath()

  # Check for Full Disk Access on macOS
  when defined(macosx) and defined(release):
    if not hasFullDiskAccess():
      showFullDiskAccessDialog()
      # Continue anyway - user might grant access later

  # Initialize Discord RPC
  initDiscordRPC()

  # Load Discord preference and apply it (with error handling to ensure UI always loads)
  var discordPref = false
  try:
    discordPref = loadDiscordEnabled()
    setDiscordEnabled(discordPref)
    debug "Discord preference loaded", enabled = discordPref
  except CatchableError as e:
    warn "Failed to load Discord preference, using default"
    debug "Discord preference load error", error = e.msg
    discordPref = false

  # Create UI with GLFW window
  let ui = newUI(800, 600)

  # Set up callbacks
  ui.onScan = proc() =
    ui.scanAll()

  ui.onClean = proc() =
    ui.cleanAll()

  # Run main event loop
  ui.run()

  # Clean up
  ui.destroyUI()

  # Shutdown Discord RPC
  shutdownDiscordRPC()

when isMainModule:
  main()
