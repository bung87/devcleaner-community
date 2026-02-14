import ../src/[config_loader, config_types, utils]

proc main() =
  echo "=== Tasks that will be created ==="
  echo ""

  let configs = loadConfigFile(builtinConfigPath)

  var taskCount = 0

  for config in configs:
    if not shouldShowDirective(config):
      continue

    taskCount += 1
    let appName = config.icon & " " & config.name
    let typeStr = if config.configType == ctSystem: "system" else: "project"
    echo taskCount, ". ", appName, " (", typeStr, ")"

  echo ""
  echo "Total: ", taskCount, " tasks will be created"

when isMainModule:
  main()
