# Package

version       = "0.1.0"
author        = "Your Name"
description   = "MacDevCleaner rewritten in Nim with GLFW and NanoVG"
license       = "MIT"
bin           = @["mac_dev_cleaner"]
srcDir        = "src"
# Dependencies

requires "nim >= 2.0.0"
requires "glfw" # glfw ─── nimterop ─── tree-sitter (for parsing C headers)
requires "nanovg" # nanovg ─── nimterop ─── tree-sitter (for parsing C headers)
requires "pixie"
requires "chroma"
requires "nregex >= 0.0.4"
requires "https://github.com/heuer/scfg-nim"
requires "https://github.com/juancarlospaco/psutil-nim >= 0.6.1"
requires "darwin"
requires "chronicles"
requires "yanyl >= 1.3.0"