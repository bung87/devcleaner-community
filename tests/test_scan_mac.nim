import std/[unittest, os, options, tempfiles]
import devcleaner/[config_parser, types, ui_utils, constants]
import scan_helpers

suite "Mac Config Scan Tests":
  test "Load mac config from builtin":
    let configs = parseConfig(BuiltinConfigContent)

    var macConfig: TaskConfig
    var found = false
    for c in configs:
      if c.name == "macos" and c.configType == ctSystem:
        macConfig = c
        found = true
        break

    check found == true
    check macConfig.name == "macos"
    check macConfig.configType == ctSystem
    echo "Mac config found:"
    echo "  name: ", macConfig.name
    echo "  has search: ", macConfig.search.isSome

  test "Mac config has search configuration":
    let configs = parseConfig(BuiltinConfigContent)

    var macConfig: TaskConfig
    for c in configs:
      if c.name == "macos" and c.configType == ctSystem:
        macConfig = c
        break

    check macConfig.search.isSome == true
    let search = macConfig.search.get()
    check search.searchType == stStatic
    echo "Search config:"
    echo "  type: ", search.searchType
    echo "  staticDirs: ", search.staticDirs

  test "Scan mac system caches":
    let configs = parseConfig(BuiltinConfigContent)

    var macConfig: TaskConfig
    for c in configs:
      if c.name == "macos" and c.configType == ctSystem:
        macConfig = c
        break

    let cacheDir = createTempDir("devcleaner-macos-", "")
    defer: removeDir(cacheDir)
    writeFile(cacheDir / "cache.bin", "cache")
    macConfig.search.get().staticDirs = @[cacheDir]

    let results = scanAndCollect(macConfig)

    check results.len == 1
    check results[0].dir == cacheDir
    check results[0].size > 0
    echo "Found ", results.len, " cache directory: ", results[0].dir

  test "Mac shouldShowDirective always returns true":
    let configs = parseConfig(BuiltinConfigContent)

    var macConfig: TaskConfig
    for c in configs:
      if c.name == "macos" and c.configType == ctSystem:
        macConfig = c
        break

    # System directives should always show
    check shouldShowDirective(macConfig) == true
    echo "shouldShowDirective(mac) = ", shouldShowDirective(macConfig)
