import devcleaner/[types, scanner]

proc scanAndCollect*(config: TaskConfig, userFolders: seq[string] = @[]): seq[tuple[dir: string, size: int64]] =
  var channel: Channel[Message]
  channel.open()
  try:
    discard scanProject(config, addr channel, userFolders)
    while true:
      let received = channel.tryRecv()
      if not received.dataAvailable:
        break
      if received.msg.kind == mkScanResult:
        result.add((dir: received.msg.dir, size: received.msg.size))
  finally:
    channel.close()
