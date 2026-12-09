import devcleaner/[config_parser, types, ui_utils, constants]

proc main() =
  echo "=== Tasks that will be created ==="
  echo ""

  let configs = parseConfig(BuiltinConfigContent)

  var taskCount = 0

  for config in configs:
    if not shouldShowDirective(config):
      continue

    taskCount += 1
    let typeStr = if config.configType == ctSystem: "system" else: "project"
    echo taskCount, ". ", config.name, " (", typeStr, ")"

  echo ""
  echo "Total: ", taskCount, " tasks will be created"

when isMainModule:
  main()
