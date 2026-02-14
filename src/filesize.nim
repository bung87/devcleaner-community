import std/[math, strutils]

const units = ["bytes", "KB", "MB", "GB", "TB", "PB", "EB", "ZB", "YB"]
const marketingDivider = 1000

proc fileSizeHumanReadable*(size: int64): string =
  if size <= 0:
    return ""
  
  var key = 0
  while key < units.len:
    let divisor = marketingDivider.float ^ key.float
    if size.float < divisor:
      let r = size.float / (marketingDivider.float ^ (key - 1).float)
      let rInt = r.int
      if r == rInt.float:
        return $rInt & " " & units[key - 1]
      else:
        return r.formatFloat(ffDecimal, precision=2) & " " & units[key - 1]
    key += 1
  
  return $size & " bytes"
