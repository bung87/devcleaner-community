## Discord Rich Presence integration
## Implements Discord IPC protocol for macOS

import std/[os, json, times, options]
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

# Use POSIX sockets directly for non-blocking I/O
proc socket(domain: cint, typ: cint, protocol: cint): cint {.importc, header: "<sys/socket.h>".}
proc connect(sockfd: cint, addrPtr: pointer, addrlen: cuint): cint {.importc, header: "<sys/socket.h>".}
proc send(sockfd: cint, buf: pointer, len: csize_t, flags: cint): cint {.importc, header: "<sys/socket.h>".}
proc close(fd: cint): cint {.importc, header: "<unistd.h>".}
proc fcntl(fd: cint, cmd: cint, arg: cint): cint {.importc, header: "<fcntl.h>".}
proc strerror(errnum: cint): cstring {.importc, header: "<string.h>".}
var errno {.importc, header: "<errno.h>".}: cint

const
  AF_UNIX = 1
  SOCK_STREAM = 1
  F_SETFL = 4
  O_NONBLOCK = 0x800
  EAGAIN = 35
  EWOULDBLOCK = EAGAIN

proc setNonBlocking(fd: cint): bool =
  let flags = fcntl(fd, F_SETFL, O_NONBLOCK)
  return flags != -1

type
  IPCSocket = object
    fd: cint

proc newIPCSocket(): IPCSocket =
  let fd = socket(AF_UNIX, SOCK_STREAM, 0)
  return IPCSocket(fd: fd)

proc isValid(s: IPCSocket): bool = s.fd >= 0

proc close(s: IPCSocket) =
  if s.fd >= 0:
    discard close(s.fd)

proc connectUnix(s: IPCSocket; path: string): bool =
  if s.fd < 0:
    return false

  # Set non-blocking before connect
  discard setNonBlocking(s.fd)

  var sockAddr: array[108, uint8]  # sockaddr_un sun_path max length
  sockAddr[0] = 1  # AF_UNIX family (little endian)
  sockAddr[1] = 0

  let pathBytes = cast[seq[byte]](path)
  for i in 0..<min(pathBytes.len, 106):
    sockAddr[i + 2] = pathBytes[i]

  let result = connect(s.fd, cast[pointer](sockAddr.addr), cast[cuint](2 + path.len))
  # Non-blocking connect returns -1 with EINPROGRESS, but for Unix sockets it often succeeds immediately
  return result == 0 or errno == EAGAIN or errno == EWOULDBLOCK

proc sendAll(s: IPCSocket; data: string): bool =
  if s.fd < 0:
    return false

  var totalSent = 0
  while totalSent < data.len:
    let remaining = data.len - totalSent
    let sent = send(s.fd, data[totalSent].unsafeAddr, remaining.csize_t, 0)
    if sent < 0:
      let err = errno
      if err == EAGAIN or err == EWOULDBLOCK:
        # Would block, consider it success for fire-and-forget
        return true
      echo "[DiscordRPC] send failed: " & $strerror(err)
      return false
    totalSent += sent
  return true

proc sendIPC(sock: IPCSocket; opcode: int32; data: JsonNode): bool =
  if not sock.isValid:
    echo "[DiscordRPC] sendIPC: socket invalid"
    return false

  let payload = $data
  var header = newString(8)
  copyMem(addr header[0], addr opcode, 4)
  let len = payload.len.int32
  copyMem(addr header[4], addr len, 4)

  echo "[DiscordRPC] sendIPC: sending " & $payload.len & " bytes"
  let result = sock.sendAll(header & payload)
  if result:
    echo "[DiscordRPC] sendIPC: send succeeded"
  else:
    echo "[DiscordRPC] sendIPC: send failed"
  return result

proc tryConnect(): IPCSocket =
  let ipcPath = getDiscordIPCPath()
  info "[DiscordRPC] tryConnect: IPC path", path = ipcPath

  var sock = newIPCSocket()
  if not sock.isValid:
    echo "[DiscordRPC] Failed to create socket"
    return IPCSocket(fd: -1)

  echo "[DiscordRPC] Connecting to " & ipcPath
  if not sock.connectUnix(ipcPath):
    echo "[DiscordRPC] Connection failed"
    sock.close()
    return IPCSocket(fd: -1)

  echo "[DiscordRPC] Connected, sending handshake"

  # Send handshake
  let data = %*{ "v": 1, "client_id": DiscordClientID }
  let payload = $data
  var header = newString(8)
  var opcode: int32 = 0
  copyMem(addr header[0], addr opcode, 4)
  let len = payload.len.int32
  copyMem(addr header[4], addr len, 4)

  if not sock.sendAll(header & payload):
    echo "[DiscordRPC] Handshake send failed"
    sock.close()
    return IPCSocket(fd: -1)

  echo "[DiscordRPC] Handshake sent successfully"
  info "Discord Rich Presence connected"
  return sock

proc discordWorker() {.thread.} =
  ## Background thread for Discord IPC communication
  var socket = IPCSocket(fd: -1)

  info "[DiscordRPC] Worker thread started"

  while not gShouldStop:
    let (available, msg) = gMessageChannel.tryRecv()
    if available:
      info "[DiscordRPC] Received command", cmd = $msg.cmd
      case msg.cmd
      of dcConnect:
        info "[DiscordRPC] Connect requested"
        if not socket.isValid:
          info "[DiscordRPC] Attempting to connect..."
          socket = tryConnect()
          if socket.isValid:
            gDiscordConnected = true
            info "[DiscordRPC] Connected successfully"
          else:
            info "[DiscordRPC] Connection failed"
        else:
          info "[DiscordRPC] Already have socket"
      of dcDisconnect:
        if socket.isValid:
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
          socket = IPCSocket(fd: -1)
          gDiscordConnected = false
      of dcSetActivity:
        info "[DiscordRPC] Setting activity", details = msg.activity.details, state = msg.activity.state
        if socket.isValid:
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
          info "[DiscordRPC] Sending activity data", json = $data
          if sendIPC(socket, 1, data):
            info "[DiscordRPC] Activity sent successfully"
          else:
            info "[DiscordRPC] Failed to send activity"
            socket = IPCSocket(fd: -1)
            gDiscordConnected = false
        else:
          info "[DiscordRPC] Cannot set activity: socket is invalid"
    sleep(100)  # 100ms polling

  # Cleanup on exit
  if socket.isValid:
    socket.close()

proc connectDiscord*() =
  ## Request connection to Discord
  info "[DiscordRPC] connectDiscord called"
  gMessageChannel.send(DiscordMessage(cmd: dcConnect))

proc disconnectDiscord*() =
  ## Request disconnection from Discord
  info "[DiscordRPC] disconnectDiscord called"
  gMessageChannel.send(DiscordMessage(cmd: dcDisconnect))

proc setDiscordEnabled*(enabled: bool) =
  ## Enable/disable Discord integration
  info "[DiscordRPC] setDiscordEnabled", enabled = enabled
  gDiscordEnabled = enabled
  if enabled:
    connectDiscord()
  else:
    disconnectDiscord()

proc isDiscordEnabled*(): bool = gDiscordEnabled
proc isDiscordConnected*(): bool = gDiscordConnected

proc updateDiscordStatus*(scanning: bool = false; totalSize: int64 = 0; itemCount: int = 0) =
  ## Update Discord status based on app state
  info "[DiscordRPC] updateDiscordStatus", enabled = gDiscordEnabled, connected = gDiscordConnected
  if not gDiscordEnabled:
    return

  var activity = DiscordActivity()
    # Temporarily remove image keys until they are configured in Discord Developer Portal
    # largeImageKey: "devcleaner",
    # largeImageText: "DevCleaner"

  if scanning:
    activity.details = "🔍 Scanning for cache files..."
    activity.state = "Looking for development artifacts"
    # activity.smallImageKey = "scan"
    # activity.smallImageText = "Scanning"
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
    activity.details = "🗑️ Found " & $itemCount & " items"
    activity.state = "Size: " & sizeStr
    # activity.smallImageKey = "trash"
    # activity.smallImageText = "Ready to clean"
    activity.startTimestamp = none(int64)
    gActivityStartTime = Time()
  else:
    activity.details = "⏳ Idle"
    activity.state = "Ready to scan"
    # activity.smallImageKey = "idle"
    # activity.smallImageText = "Idle"
    activity.startTimestamp = none(int64)
    gActivityStartTime = Time()

  gMessageChannel.send(DiscordMessage(cmd: dcSetActivity, activity: activity))

proc initDiscordRPC*() =
  ## Initialize Discord RPC worker thread
  info "[DiscordRPC] initDiscordRPC called"
  gMessageChannel.open()
  info "[DiscordRPC] Channel opened"
  createThread(gWorkerThread, discordWorker)
  info "[DiscordRPC] Worker thread created"

proc shutdownDiscordRPC*() =
  ## Shutdown Discord RPC
  info "[DiscordRPC] shutdownDiscordRPC called"
  gShouldStop = true
  joinThread(gWorkerThread)
  gMessageChannel.close()
  info "[DiscordRPC] Shutdown complete"
