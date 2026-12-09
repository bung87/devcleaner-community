import std/[unittest, os, options, tempfiles]
import devcleaner/[config_parser, types, ui_utils, constants]
import scan_helpers


suite "Nim Config Scan Tests":
  test "Load nim config from builtin":
    let configs = parseConfig(BuiltinConfigContent)

    var nimConfig: TaskConfig
    var found = false
    for c in configs:
      if c.name == "nim" and c.configType == ctProject:
        nimConfig = c
        found = true
        break

    check found == true
    check nimConfig.name == "nim"
    check nimConfig.configType == ctProject
    check nimConfig.bin == @["nim"]
    check nimConfig.search.isSome == true
    echo "Nim search config present: ", nimConfig.search.isSome

  test "Nim config has recursive search configuration":
    let configs = parseConfig(BuiltinConfigContent)

    var nimConfig: TaskConfig
    for c in configs:
      if c.name == "nim" and c.configType == ctProject:
        nimConfig = c
        break

    check nimConfig.search.isSome == true
    let search = nimConfig.search.get()
    check search.searchType == stRecursive
    check search.base == "~"
    check search.recursiveTargets.len > 0
    check search.recursiveTargets[0] == "nimcache"
    check search.recursiveMarkers.len > 0
    echo "Search type: ", search.searchType
    echo "Recursive target: ", search.recursiveTargets
    echo "Markers: ", search.recursiveMarkers
    echo "Skip hidden: ", search.recursiveSkipHidden

  test "Scan nimcache directories":
    let configs = parseConfig(BuiltinConfigContent)

    var nimConfig: TaskConfig
    for c in configs:
      if c.name == "nim" and c.configType == ctProject:
        nimConfig = c
        break

    let scanRoot = createTempDir("devcleaner-nim-", "")
    defer: removeDir(scanRoot)
    let projectDir = scanRoot / "project"
    let targetDir = projectDir / "nimcache"
    createDir(targetDir)
    writeFile(projectDir / "project.nimble", "version = \"1.0.0\"")
    writeFile(targetDir / "cache.bin", "cache")

    let results = scanAndCollect(nimConfig, @[projectDir])

    check results.len == 1
    check results[0].dir == targetDir
    check results[0].size > 0
    echo "Found ", results.len, " nimcache directory: ", results[0].dir

  test "Check shouldShowDirective for nim":
    let configs = parseConfig(BuiltinConfigContent)

    var nimConfig: TaskConfig
    for c in configs:
      if c.name == "nim" and c.configType == ctProject:
        nimConfig = c
        break

    echo "\nNim config:"
    echo "  bin: '", nimConfig.bin, "'"
    echo "  has search: ", nimConfig.search.isSome

    let shouldShow = shouldShowDirective(nimConfig)
    echo "  shouldShowDirective: ", shouldShow

    # Nim has bin and search config, should show
    check shouldShow == true

  test "Nimble config has static search configuration":
    let configs = parseConfig(BuiltinConfigContent)

    var nimbleConfig: TaskConfig
    for c in configs:
      if c.name == "nimble" and c.configType == ctProject:
        nimbleConfig = c
        break

    check nimbleConfig.search.isSome == true
    let search = nimbleConfig.search.get()
    check search.searchType == stStatic
    check search.staticDirs.len > 0
    echo "Nimble static dirs: ", search.staticDirs

  test "Scan nimble static directories":
    let configs = parseConfig(BuiltinConfigContent)

    var nimbleConfig: TaskConfig
    for c in configs:
      if c.name == "nimble" and c.configType == ctProject:
        nimbleConfig = c
        break

    let cacheDir = createTempDir("devcleaner-nimble-", "")
    defer: removeDir(cacheDir)
    writeFile(cacheDir / "cache.bin", "cache")
    nimbleConfig.search.get().staticDirs = @[cacheDir]

    let results = scanAndCollect(nimbleConfig)

    check results.len == 1
    check results[0].dir == cacheDir
    check results[0].size > 0
    echo "Found ", results.len, " nimble directory: ", results[0].dir

  test "Choosenim config has static search configuration":
    let configs = parseConfig(BuiltinConfigContent)

    var choosenimConfig: TaskConfig
    for c in configs:
      if c.name == "choosenim" and c.configType == ctProject:
        choosenimConfig = c
        break

    check choosenimConfig.search.isSome == true
    let search = choosenimConfig.search.get()
    check search.searchType == stStatic
    check search.staticDirs.len > 0
    echo "Choosenim static dirs: ", search.staticDirs

  test "Scan choosenim static directories":
    let configs = parseConfig(BuiltinConfigContent)

    var choosenimConfig: TaskConfig
    for c in configs:
      if c.name == "choosenim" and c.configType == ctProject:
        choosenimConfig = c
        break

    let cacheDir = createTempDir("devcleaner-choosenim-", "")
    defer: removeDir(cacheDir)
    writeFile(cacheDir / "cache.bin", "cache")
    choosenimConfig.search.get().staticDirs = @[cacheDir]

    let results = scanAndCollect(choosenimConfig)

    check results.len == 1
    check results[0].dir == cacheDir
    check results[0].size > 0
    echo "Found ", results.len, " choosenim directory: ", results[0].dir
