import std/[unittest, os, tempfiles]
import devcleaner/readme_summarizer

suite "File tree generation":
  test "Include all children of subdirectories":
    let scanRoot = createTempDir("devcleaner-file-tree-", "")
    defer: removeDir(scanRoot)
    let projectDir = scanRoot / "project"
    createDir(projectDir / "src")
    writeFile(projectDir / "src" / "main.nim", "")
    writeFile(projectDir / "src" / "util.nim", "")
    writeFile(projectDir / "README.md", "")

    let tree = generateFileTree(projectDir)
    check tree == "project\n├── src\n│   ├── main.nim\n│   └── util.nim\n└── README.md"

  test "Preserve single-child directories":
    let scanRoot = createTempDir("devcleaner-file-tree-", "")
    defer: removeDir(scanRoot)
    let projectDir = scanRoot / "project"
    createDir(projectDir / "src")
    writeFile(projectDir / "src" / "main.nim", "")

    let tree = generateFileTree(projectDir)
    check tree == "project\n└── src\n    └── main.nim"

  test "Sort case-insensitively and skip ignored entries":
    let scanRoot = createTempDir("devcleaner-file-tree-", "")
    defer: removeDir(scanRoot)
    let projectDir = scanRoot / "project"
    createDir(projectDir / "src")
    createDir(projectDir / ".git")
    createDir(projectDir / "node_modules" / "pkg")
    writeFile(projectDir / "src" / "main.nim", "")
    writeFile(projectDir / ".git" / "config", "")
    writeFile(projectDir / "node_modules" / "pkg" / "index.js", "")
    writeFile(projectDir / ".hidden", "")
    writeFile(projectDir / "B.txt", "")
    writeFile(projectDir / "a.txt", "")

    let tree = generateFileTree(projectDir)
    check tree == "project\n├── src\n│   └── main.nim\n├── a.txt\n└── B.txt"

  test "Show depth marker at the depth limit":
    let scanRoot = createTempDir("devcleaner-file-tree-", "")
    defer: removeDir(scanRoot)
    let projectDir = scanRoot / "project"
    createDir(projectDir / "src")
    writeFile(projectDir / "src" / "main.nim", "")

    let tree = generateFileTree(projectDir, maxDepth = 1)
    check tree == "project\n└── src\n    └── ..."
