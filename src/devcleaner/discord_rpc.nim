## Discord Rich Presence integration
## Implements Discord IPC protocol for macOS

import std/[net, os, json, times, strutils, options]
import chronicles

const
  DiscordClientID = "1343920185208045608"  # Application ID from Discord Developer Portal
  IPCPath = "/tmp/discord-ipc-0"

var
  gDiscordEnabled: bool = false
  gDiscordConnected: bool = false
  gDiscordSocket: Socket = nil
  gActivityStartTime: Time = Time()
  gLastActivity: JsonNode = nil

type
  DiscordActivity* = object
    details*: string
    state*: string
    largeImageKey*: string
    largeImageText*: string
    smallImageKey*: string
    smallImageText*: string
    startTimestamp*: Option[int64]

proc getDiscordIPCPath(): string =
  ## Get the Discord IPC socket path
  # Discord uses /tmp on macOS, not the user's private temp dir
  when defined(macosx):
    let tmpDir = "/tmp/"
  else:
    let tmpDir = getTempDir()
  for i in 0..9:
    let path = tmpDir & "discord-ipc-" & $i
    echo "[DiscordRPC] Checking IPC path: " & path & " exists: " & $fileExists(path)
    if fileExists(path):
      echo "[DiscordRPC] Found Discord IPC at: " & path
      return path
  let defaultPath = tmpDir & "discord-ipc-0"
  echo "[DiscordRPC] Using default IPC path: " & defaultPath
  return defaultPath

proc sendIPC(opcode: int32, data: JsonNode): bool =
  ## Send IPC message to Discord
  if gDiscordSocket.isNil or not gDiscordConnected:
    echo "[DiscordRPC] Cannot send IPC: socket nil or not connected"
    return false

  let payload = $data
  let header = newString(8)
  copyMem(addr header[0], addr opcode, 4)
  let len = payload.len.int32
  copyMem(addr header[4], addr len, 4)

  echo "[DiscordRPC] Sending IPC opcode=" & $opcode & " payload=" & payload[0..min(100, payload.len-1)]

  try:
    gDiscordSocket.send(header & payload)
    echo "[DiscordRPC] IPC message sent successfully"
    return true
  except:
    echo "[DiscordRPC] Failed to send IPC message: " & getCurrentExceptionMsg()
    gDiscordConnected = false
    return false

proc handshake(): bool =
  ## Send handshake to Discord
  let data = %*{ "v": 1, "client_id": DiscordClientID }
  return sendIPC(0, data)

proc setActivity*(activity: DiscordActivity) =
  ## Update Discord Rich Presence activity
  if not gDiscordEnabled or not gDiscordConnected:
    return

  var act = %*{}

  if activity.details.len > 0:
    act["details"] = %activity.details
  if activity.state.len > 0:
    act["state"] = %activity.state

  var assets = %*{}
  if activity.largeImageKey.len > 0:
    assets["large_image"] = %activity.largeImageKey
    if activity.largeImageText.len > 0:
      assets["large_text"] = %activity.largeImageText
  if activity.smallImageKey.len > 0:
    assets["small_image"] = %activity.smallImageKey
    if activity.smallImageText.len > 0:
      assets["small_text"] = %activity.smallImageText

  if assets.len > 0:
    act["assets"] = assets

  if activity.startTimestamp.isSome:
    act["timestamps"] = %*{
      "start": activity.startTimestamp.get
    }

  let data = %*{
    "cmd": "SET_ACTIVITY",
    "args": {
      "pid": getCurrentProcessId(),
      "activity": act
    },
    "nonce": $epochTime()
  }

  discard sendIPC(1, data)
  gLastActivity = act

proc clearActivity*() =
  ## Clear Discord Rich Presence
  if not gDiscordConnected:
    return

  let data = %*{
    "cmd": "SET_ACTIVITY",
    "args": {
      "pid": getCurrentProcessId()
    },
    "nonce": $epochTime()
  }
  discard sendIPC(1, data)
  gLastActivity = nil

proc connectDiscord*(): bool =
  ## Connect to Discord IPC
  echo "[DiscordRPC] connectDiscord called, current state: connected=" & $gDiscordConnected
  if gDiscordConnected:
    echo "[DiscordRPC] Already connected"
    return true

  let ipcPath = getDiscordIPCPath()
  if not fileExists(ipcPath):
    echo "[DiscordRPC] Discord IPC not found at: " & ipcPath
    warn "Discord IPC not found", path = ipcPath
    return false

  echo "[DiscordRPC] Attempting to connect to: " & ipcPath
  try:
    gDiscordSocket = newSocket(AF_UNIX, SOCK_STREAM, IPPROTO_IP)
    echo "[DiscordRPC] Socket created"
    gDiscordSocket.connectUnix(ipcPath)
    echo "[DiscordRPC] Socket connected"
    gDiscordConnected = true

    if handshake():
      echo "[DiscordRPC] Handshake successful"
      info "Discord Rich Presence connected"
      return true
    else:
      echo "[DiscordRPC] Handshake failed"
      gDiscordConnected = false
      gDiscordSocket.close()
      gDiscordSocket = nil
      return false
  except:
    echo "[DiscordRPC] Connection exception: " & getCurrentExceptionMsg()
    gDiscordConnected = false
    if not gDiscordSocket.isNil:
      gDiscordSocket.close()
      gDiscordSocket = nil
    return false

proc disconnectDiscord*() =
  ## Disconnect from Discord
  if gDiscordConnected:
    clearActivity()
    gDiscordConnected = false
  if not gDiscordSocket.isNil:
    gDiscordSocket.close()
    gDiscordSocket = nil
    info "Discord Rich Presence disconnected"

proc isDiscordEnabled*(): bool =
  ## Check if Discord integration is enabled
  return gDiscordEnabled

proc setDiscordEnabled*(enabled: bool) =
  ## Enable/disable Discord integration
  echo "[DiscordRPC] setDiscordEnabled called: " & $enabled
  gDiscordEnabled = enabled
  if enabled:
    echo "[DiscordRPC] Enabling Discord, attempting to connect..."
    let connected = connectDiscord()
    echo "[DiscordRPC] Connection result: " & $connected
  else:
    echo "[DiscordRPC] Disabling Discord..."
    disconnectDiscord()

proc isDiscordConnected*(): bool =
  ## Check if connected to Discord
  return gDiscordConnected

proc updateDiscordStatus*(scanning: bool = false, totalSize: int64 = 0, itemCount: int = 0) =
  ## Update Discord status based on app state
  echo "[DiscordRPC] updateDiscordStatus called: scanning=" & $scanning & " totalSize=" & $totalSize & " itemCount=" & $itemCount
  echo "[DiscordRPC] Current state: enabled=" & $gDiscordEnabled & " connected=" & $gDiscordConnected

  if not gDiscordEnabled:
    echo "[DiscordRPC] Discord not enabled, skipping"
    return

  if not gDiscordConnected:
    echo "[DiscordRPC] Not connected, attempting to connect..."
    if not connectDiscord():
      echo "[DiscordRPC] Failed to connect, skipping status update"
      return
    echo "[DiscordRPC] Connected successfully"

  var activity = DiscordActivity(
    largeImageKey: "devcleaner",
    largeImageText: "DevCleaner"
  )

  if scanning:
    activity.details = "Scanning for cache files..."
    activity.state = "Looking for development artifacts"
    activity.smallImageKey = "scan"
    activity.smallImageText = "Scanning"
    if gActivityStartTime == Time():
      gActivityStartTime = now().toTime()
    activity.startTimestamp = some(gActivityStartTime.toUnix)
  elif totalSize > 0:
    let sizeStr = if totalSize > 1024 * 1024 * 1024:
      $(totalSize div (1024 * 1024 * 1024)) & " GB"
    elif totalSize > 1024 * 1024:
      $(totalSize div (1024 * 1024)) & " MB"
    else:
      $(totalSize div 1024) & " KB"

    activity.details = "Found " & $itemCount & " items"
    activity.state = "Size: " & sizeStr
    activity.smallImageKey = "trash"
    activity.smallImageText = "Ready to clean"
    activity.startTimestamp = none(int64)
    gActivityStartTime = Time()
  else:
    activity.details = "Idle"
    activity.state = "Ready to scan"
    activity.smallImageKey = "idle"
    activity.smallImageText = "Idle"
    activity.startTimestamp = none(int64)
    gActivityStartTime = Time()

  echo "[DiscordRPC] Setting activity: details=" & activity.details & " state=" & activity.state
  setActivity(activity)
  echo "[DiscordRPC] Activity set successfully"
