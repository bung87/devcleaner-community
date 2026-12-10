import std/unittest
import devcleaner/ui_widgets

suite "Dialog layout":
  test "Keep the requested width when the window is wide enough":
    check scaledDialogWidth(360, 1000, 1) == 360
    check scaledDialogWidth(360, 1000, 2) == 720

  test "Clamp the dialog and keep the right button inside a narrow window":
    let screenW = 600.0
    let scale = 2.0
    let dialogW = scaledDialogWidth(360, screenW, scale)
    let dialogX = (screenW - dialogW) / 2
    let rightPadding = 20.0 * scale
    let buttonW = 100.0 * scale
    let primaryRight = dialogX + dialogW - rightPadding

    check dialogW == 480
    check primaryRight - buttonW >= 0
    check primaryRight <= screenW

  test "Avoid a negative width for very small windows":
    check scaledDialogWidth(360, 100, 2) == 0

  test "Reuse text layout until content or geometry changes":
    check textLayoutNeedsUpdate("", "cached", 0, 400, 0, 1)
    check not textLayoutNeedsUpdate("cached", "cached", 400, 400, 1, 1)
    check textLayoutNeedsUpdate("cached", "changed", 400, 400, 1, 1)
    check textLayoutNeedsUpdate("cached", "cached", 400, 500, 1, 1)
    check textLayoutNeedsUpdate("cached", "cached", 400, 400, 1, 2)
