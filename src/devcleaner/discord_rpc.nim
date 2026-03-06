## Discord Rich Presence integration
## Implements Discord IPC protocol for macOS

import std/[net, os, json, times, options]
import chronicles

const
  DiscordClientID = "1343920185208045608"  # Application ID from Discord Developer Portal

type
  DiscordActivity* = object
    details*: string
    state*: string
    largeImageKey*: string
    largeImageText*: string
    smallImageKey*: string
    smallImageText*: string
    startTimestamp*: Option[int64]

  DiscordCmd = enum
    dcConnect
    dcDisconnect
    dcSetActivity

  DiscordMessage = object
    cmd: DiscordCmd
    activity: DiscordActivity

var
  gDiscordEnabled: bool = false
  gDiscordConnected: bool = false
  gDiscordSocket: Socket = nil
  gActivityStartTime: Time = Time()
  gMessageChannel: Channel[DiscordMessage]
  gWorkerThread: Thread[void]
  gShouldStop: bool = false

proc getDiscordIPCPath(): string =
  let tmpDir = getTempDir()
  for i in 0..9:
    let path = tmpDir & "discord-ipc-" & $i
    if fileExists(path):
      return path
  return tmpDir & "discord-ipc-0"

proc sendIPC(socket: Socket; opcode: int32; data: JsonNode): bool =
  if socket.isNil:
    return false

  let payload = $data
  var header = newString(8)
  copyMem(addr header[0], addr opcode, 4)
  let len = payload.len.int32
  copyMem(addr header[4], addr len, 4)

  try:
    socket.send(header & payload)
    return true
  except:
    return false

proc tryConnect(): Socket =
  let ipcPath = getDiscordIPCPath()
  try:
    var socket = newSocket(AF_UNIX, SOCK_STREAM, IPPROTO_IP)
    socket.connectUnix(ipcPath)

    # Send handshake
    let data = %*{ "v": 1, "client_id": DiscordClientID }
    let payload = $data
    var header = newString(8)
    var opcode: int32 = 0
    copyMem(addr header[0], addr opcode, 4)
    let len = payload.len.int32
    copyMem(addr header[4], addr len, 4)
    socket.send(header & payload)

    info "Discord Rich Presence connected"
    return socket
  except:
    return nil

proc discordWorker() {.thread.} =
  ## Background thread for Discord IPC communication
  var socket: Socket = nil

  while not gShouldStop:
    let (available, msg) = gMessageChannel.tryRecv()
    if available:
      case msg.cmd
      of dcConnect:
        if socket.isNil:
          socket = tryConnect()
          if not socket.isNil:
            gDiscordConnected = true
      of dcDisconnect:
        if not socket.isNil:
          try:
            let data = %*{
              "cmd": "SET_ACTIVITY",
              "args": { "pid": getCurrentProcessId() },
              "nonce": $epochTime()
            }
            discard sendIPC(socket, 1, data)
            socket.close()
          except:
            discard
          socket = nil
          gDiscordConnected = false
      of dcSetActivity:
        if not socket.isNil:
          var act = %*{}
          if msg.activity.details.len > 0:
            act["details"] = %msg.activity.details
          if msg.activity.state.len > 0:
            act["state"] = %msg.activity.state

          var assets = %*{}
          if msg.activity.largeImageKey.len > 0:
            assets["large_image"] = %msg.activity.largeImageKey
            if msg.activity.largeImageText.len > 0:
              assets["large_text"] = %msg.activity.largeImageText
          if msg.activity.smallImageKey.len > 0:
            assets["small_image"] = %msg.activity.smallImageKey
            if msg.activity.smallImageText.len > 0:
              assets["small_text"] = %msg.activity.smallImageText

          if assets.len > 0:
            act["assets"] = assets

          if msg.activity.startTimestamp.isSome:
            act["timestamps"] = %*{ "start": msg.activity.startTimestamp.get }

          let data = %*{
            "cmd": "SET_ACTIVITY",
            "args": { "pid": getCurrentProcessId(), "activity": act },
            "nonce": $epochTime()
          }
          if not sendIPC(socket, 1, data):
            # Failed to send, mark as disconnected
            socket = nil
            gDiscordConnected = false
    sleep(100)  # 100ms polling

  # Cleanup on exit
  if not socket.isNil:
    try:
      socket.close()
    except:
      discard

proc connectDiscord*() =
  ## Request connection to Discord
  gMessageChannel.send(DiscordMessage(cmd: dcConnect))

proc disconnectDiscord*() =
  ## Request disconnection from Discord
  gMessageChannel.send(DiscordMessage(cmd: dcDisconnect))

proc setDiscordEnabled*(enabled: bool) =
  ## Enable/disable Discord integration
  gDiscordEnabled = enabled
  if enabled:
    connectDiscord()
  else:
    disconnectDiscord()

proc isDiscordEnabled*(): bool = gDiscordEnabled
proc isDiscordConnected*(): bool = gDiscordConnected

proc updateDiscordStatus*(scanning: bool = false; totalSize: int64 = 0; itemCount: int = 0) =
  ## Update Discord status based on app state
  if not gDiscordEnabled:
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

  gMessageChannel.send(DiscordMessage(cmd: dcSetActivity, activity: activity))

proc initDiscordRPC*() =
  ## Initialize Discord RPC worker thread
  gMessageChannel.open()
  createThread(gWorkerThread, discordWorker)

proc shutdownDiscordRPC*() =
  ## Shutdown Discord RPC
  gShouldStop = true
  joinThread(gWorkerThread)
  gMessageChannel.close()
