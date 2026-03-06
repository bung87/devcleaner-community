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
  let tmpDir = getTempDir()
  for i in 0..9:
    let path = tmpDir & "discord-ipc-" & $i
    if fileExists(path):
      return path
  return tmpDir & "discord-ipc-0"

proc sendIPC(opcode: int32, data: JsonNode): bool =
  ## Send IPC message to Discord
  if gDiscordSocket.isNil or not gDiscordConnected:
    return false

  let payload = $data
  let header = newString(8)
  copyMem(addr header[0], addr opcode, 4)
  let len = payload.len.int32
  copyMem(addr header[4], addr len, 4)

  try:
    gDiscordSocket.send(header & payload)
    return true
  except:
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
  if gDiscordConnected:
    return true

  let ipcPath = getDiscordIPCPath()
  if not fileExists(ipcPath):
    warn "Discord IPC not found", path = ipcPath
    return false

  try:
    gDiscordSocket = newSocket(AF_UNIX, SOCK_STREAM, IPPROTO_IP)
    gDiscordSocket.connectUnix(ipcPath)
    gDiscordConnected = true

    if handshake():
      info "Discord Rich Presence connected"
      return true
    else:
      gDiscordConnected = false
      gDiscordSocket.close()
      gDiscordSocket = nil
      return false
  except:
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
  gDiscordEnabled = enabled
  if enabled:
    discard connectDiscord()
  else:
    disconnectDiscord()

proc isDiscordConnected*(): bool =
  ## Check if connected to Discord
  return gDiscordConnected

proc updateDiscordStatus*(scanning: bool = false, totalSize: int64 = 0, itemCount: int = 0) =
  ## Update Discord status based on app state
  if not gDiscordEnabled:
    return

  if not gDiscordConnected:
    if not connectDiscord():
      return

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

  setActivity(activity)
