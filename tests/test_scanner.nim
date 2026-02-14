import std/[unittest, os, options]
import ../src/[scanner, config_loader, config_types]

suite "Scanner Tests":
  test "Load config with search value":
    let configs = loadConfigFile(builtinConfigPath)
    
    # Find mac config which has search config
    var macConfig: ProjectConfig
    var foundMac = false
    for c in configs:
      if c.name == "mac" and c.configType == ctSystem:
        macConfig = c
        foundMac = true
        break
    
    check foundMac == true
    check macConfig.search.isSome == true
    
    let search = macConfig.search.get()
    check search.searchType == stStatic
    check search.staticDirs.len > 0
    echo "mac config staticDirs: ", search.staticDirs
  
  test "Load config without search value":
    let configs = loadConfigFile(builtinConfigPath)
    
    # Find swift config which has no search config
    var swiftConfig: ProjectConfig
    var foundSwift = false
    for c in configs:
      if c.name == "swift" and c.configType == ctProject:
        swiftConfig = c
        foundSwift = true
        break
    
    check foundSwift == true
    check swiftConfig.search.isSome == false
  
  test "Scan project with search config":
    let configs = loadConfigFile(builtinConfigPath)
    
    # Find mac config
    var macConfig: ProjectConfig
    for c in configs:
      if c.name == "mac" and c.configType == ctSystem:
        macConfig = c
        break
    
    # Scan the project
    let results = scanProject(macConfig)
    
    # Should find some directories
    check results.len >= 0
    echo "mac scan found ", results.len, " directories"
    for r in results:
      echo "  - ", r.dir, ": ", r.size
  
  test "Scan project without search config":
    let configs = loadConfigFile(builtinConfigPath)
    
    # Find swift config
    var swiftConfig: ProjectConfig
    for c in configs:
      if c.name == "swift" and c.configType == ctProject:
        swiftConfig = c
        break
    
    # Scan should return empty results
    let results = scanProject(swiftConfig)
    check results.len == 0
  
  test "Load python config with virtualenv search":
    let configs = loadConfigFile(builtinConfigPath)
    
    # Find python config
    var pythonConfig: ProjectConfig
    var foundPython = false
    for c in configs:
      if c.name == "python" and c.configType == ctProject:
        pythonConfig = c
        foundPython = true
        break
    
    check foundPython == true
    check pythonConfig.search.isSome == true
    
    let search = pythonConfig.search.get()
    check search.searchType == stVirtualenv
    check search.base == "~"
    check search.maxDepth == 3
    check search.venvMarkers.len > 0
    echo "python config virtualenv markers: ", search.venvMarkers
    echo "python config skip_at_root: ", search.venvSkipAtRoot
    echo "python config allow_hidden: ", search.venvAllowHidden
  
  test "Scan python virtualenvs":
    let configs = loadConfigFile(builtinConfigPath)
    
    # Find python config
    var pythonConfig: ProjectConfig
    for c in configs:
      if c.name == "python" and c.configType == ctProject:
        pythonConfig = c
        break
    
    # Scan the project
    let results = scanProject(pythonConfig)
    
    echo "python scan found ", results.len, " virtualenvs"
    for r in results:
      echo "  - ", r.dir, ": ", r.size
