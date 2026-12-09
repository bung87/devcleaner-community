import std/[unittest, os, options, tempfiles]
import devcleaner/[config_parser, types, ui_utils, constants]
import scan_helpers

suite "Node Config Scan Tests":
  test "Load node config from builtin":
    let configs = parseConfig(BuiltinConfigContent)

    var nodeConfig: TaskConfig
    var found = false
    for c in configs:
      if c.name == "node" and c.configType == ctProject:
        nodeConfig = c
        found = true
        break

    check found == true
    check nodeConfig.name == "node"
    check nodeConfig.configType == ctProject
    check nodeConfig.bin == @["node"]
    check nodeConfig.search.isSome == true
    let search = nodeConfig.search.get()
    check search.recursiveMarkers.len > 0
    check search.recursiveTargets.len > 0
    echo "Node markers: ", search.recursiveMarkers
    echo "Node targets: ", search.recursiveTargets

  test "Node config has search configuration":
    let configs = parseConfig(BuiltinConfigContent)

    var nodeConfig: TaskConfig
    for c in configs:
      if c.name == "node" and c.configType == ctProject:
        nodeConfig = c
        break

    check nodeConfig.search.isSome == true
    let search = nodeConfig.search.get()
    check search.searchType == stRecursive
    check search.base == "~"
    check search.recursiveTargets == @["node_modules"]
    check search.recursiveMarkers == @["package.json"]
    echo "Search type: ", search.searchType
    echo "Recursive targets: ", search.recursiveTargets
    echo "Skip directories: ", search.skipDirs
    echo "Skip hidden: ", search.recursiveSkipHidden

  test "Scan node_modules directories":
    let configs = parseConfig(BuiltinConfigContent)

    var nodeConfig: TaskConfig
    for c in configs:
      if c.name == "node" and c.configType == ctProject:
        nodeConfig = c
        break

    let scanRoot = createTempDir("devcleaner-node-", "")
    defer: removeDir(scanRoot)
    let projectDir = scanRoot / "project"
    let targetDir = projectDir / "node_modules"
    createDir(targetDir)
    writeFile(projectDir / "package.json", "{}")
    writeFile(targetDir / "cache.bin", "cache")

    let results = scanAndCollect(nodeConfig, @[projectDir])

    check results.len == 1
    check results[0].dir == targetDir
    check results[0].size > 0
    echo "Found ", results.len, " node_modules directory: ", results[0].dir

  test "Check shouldShowDirective for node":
    let configs = parseConfig(BuiltinConfigContent)

    var nodeConfig: TaskConfig
    for c in configs:
      if c.name == "node" and c.configType == ctProject:
        nodeConfig = c
        break

    echo "\nNode config:"
    echo "  bin: '", nodeConfig.bin, "'"
    echo "  has search: ", nodeConfig.search.isSome

    let shouldShow = shouldShowDirective(nodeConfig)
    echo "  shouldShowDirective: ", shouldShow
    check shouldShow == true
