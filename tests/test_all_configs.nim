import std/[unittest, os, options, tempfiles]
import devcleaner/[config_parser, types, constants]
import scan_helpers

suite "All Configs Scan Test":
  test "Load all configs and check which have search":
    let configs = parseConfig(BuiltinConfigContent)

    echo "\nAll configs:"
    for c in configs:
      let hasSearch = if c.search.isSome: "YES" else: "NO"
      let searchType = if c.search.isSome: $c.search.get().searchType else: "N/A"
      echo "  - ", c.name, " (", c.configType, ") - search: ", hasSearch, " type: ", searchType

  test "Scan all configs with search":
    let configs = parseConfig(BuiltinConfigContent)
    let scanRoot = createTempDir("devcleaner-all-configs-", "")
    defer: removeDir(scanRoot)
    writeFile(scanRoot / "cache.bin", "cache")

    echo "\nScanning all configs with search:"
    for c in configs:
      if c.search.isSome:
        let search = c.search.get()
        case search.searchType
        of stStatic:
          search.staticDirs = @[scanRoot]
        of stRecursive, stRegex:
          search.base = scanRoot

        echo "\nScanning ", c.name, "..."
        let results = scanAndCollect(c)
        echo "  Found ", results.len, " directories"
        for r in results:
          echo "    - ", r.dir
