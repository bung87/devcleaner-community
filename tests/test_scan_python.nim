import std/[unittest, os, options, tempfiles]
import devcleaner/[config_parser, types, constants]
import scan_helpers

suite "Python Config Scan Tests":
  test "Load python config from builtin":
    let configs = parseConfig(BuiltinConfigContent)

    var pythonConfig: TaskConfig
    var found = false
    for c in configs:
      if c.name == "python" and c.configType == ctProject:
        pythonConfig = c
        found = true
        break

    check found == true
    check pythonConfig.name == "python"
    check pythonConfig.configType == ctProject
    check pythonConfig.bin == @["python", "python3"]
    check pythonConfig.search.isSome == true
    let search = pythonConfig.search.get()
    check search.recursiveMarkers.len > 0
    check search.recursiveTargets.len > 0
    echo "Python markers: ", search.recursiveMarkers
    echo "Python targets: ", search.recursiveTargets

  test "Python config has search configuration":
    let configs = parseConfig(BuiltinConfigContent)

    var pythonConfig: TaskConfig
    for c in configs:
      if c.name == "python" and c.configType == ctProject:
        pythonConfig = c
        break

    check pythonConfig.search.isSome == true
    let search = pythonConfig.search.get()
    check search.searchType == stRecursive
    check search.base == "~"
    check "pyvenv.cfg" in search.recursiveMarkers
    check ".venv" in search.recursiveAllowHidden
    echo "Search type: ", search.searchType
    echo "Python markers: ", search.recursiveMarkers
    echo "Allowed hidden directories: ", search.recursiveAllowHidden

  test "Scan python virtualenvs":
    let configs = parseConfig(BuiltinConfigContent)

    var pythonConfig: TaskConfig
    for c in configs:
      if c.name == "python" and c.configType == ctProject:
        pythonConfig = c
        break

    let scanRoot = createTempDir("devcleaner-python-", "")
    defer: removeDir(scanRoot)
    let venvDir = scanRoot / ".venv"
    let targetDir = venvDir / "lib"
    createDir(targetDir)
    writeFile(venvDir / "pyvenv.cfg", "home = /usr/local/bin")
    writeFile(targetDir / "cache.bin", "cache")

    let results = scanAndCollect(pythonConfig, @[venvDir])

    check results.len == 1
    check results[0].dir == targetDir
    check results[0].size > 0
    echo "Found ", results.len, " virtualenv cache directory: ", results[0].dir

  test "Check fixture directory for virtualenvs manually":
    let home = createTempDir("devcleaner-python-manual-", "")
    defer: removeDir(home)
    let venvBin = home / "project" / ".venv" / "bin"
    createDir(venvBin)
    writeFile(venvBin / "python", "")
    echo "Checking fixture directory: ", home

    var foundVenvs: seq[string] = @[]
    for kind, path in walkDir(home):
      if kind == pcDir:
        for subKind, subPath in walkDir(path):
          if subKind == pcDir:
            let subName = extractFilename(subPath)
            if subName == ".venv" or subName == "venv":
              echo "Found potential venv: ", subPath
              if fileExists(subPath / "bin" / "python"):
                echo "  -> Has bin/python"
                foundVenvs.add(subPath)
              elif fileExists(subPath / "bin" / "python3"):
                echo "  -> Has bin/python3"
                foundVenvs.add(subPath)

    echo "Total venvs found: ", foundVenvs.len
    check foundVenvs.len == 1
