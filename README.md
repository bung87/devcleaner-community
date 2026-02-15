# MacDevCleaner

A fast, lightweight macOS disk cleaner for developers, rewritten in Nim.

![Screenshot](./screenshot.png)

## Features

- **Project Cache Detection** - Automatically finds and cleans build artifacts from:
  - Rust (Cargo), Zig, Swift, Nim
  - Gradle, Maven
  - Node.js, Composer
  - Flutter, Haskell, Elixir, Python

- **System Cache Cleaning** - Safely clean:
  - Xcode DerivedData, Archives, DeviceSupport
  - iOS Simulator caches
  - macOS user caches
  - Old node_modules directories
  - Python virtual environments
  - Ruby gem caches

- **Modern UI** - Built with [Windy](https://github.com/treeform/windy) and [Pixie](https://github.com/treeform/pixie) for smooth, native performance

- **Configurable** - All cleaning rules defined in a single [scfg](https://github.com/heuer/scfg-nim) config file

## Installation

### Prerequisites

- macOS 10.14+
- [Nim](https://nim-lang.org/) 2.0.0+

### Build from Source

```bash
# Clone the repository
git clone https://github.com/yourusername/MacDevCleaner.git
cd MacDevCleaner

# Install dependencies
nimble install

# Build release version
nimble build -d:release

# Run
./mac_dev_cleaner
```

## Usage

1. Launch the application
2. Click **Scan** to analyze cache directories
3. Review the found items and their sizes
4. Click **Clean** to remove selected caches

## Configuration

Cleaning rules are defined in `config/builtin.scfg`. The format supports:

```scfg
project node {
    icon 📦
    search {
        type recursive
        base "~"
        max_depth 3
        target node_modules
        skip_dirs Applications Desktop Movies Music Pictures Public
        skip_hidden true
    }
}

project python {
    icon 🐍
    search {
        type recursive
        base "~"
        max_depth 3
        markers bin/python bin/python3 Scripts/python.exe pyvenv.cfg
        skip_dirs Applications Desktop Movies Music Pictures Library
        allow_hidden .venv .env
        skip_hidden true
    }
}

system mac {
    icon 🖥️
    search {
        type static
        dirs "~/Library/Caches/" "~/Library/Developer/Xcode/DerivedData"
        skip_dirs "/Library/Caches/"
    }
}
```

## Project Structure

```
MacDevCleaner/
├── config/
│   └── builtin.scfg      # Cleaning rules configuration
├── src/
│   ├── apps/             # System cache scanners (iOS, Mac, Node, Python, Ruby)
│   ├── types.nim         # Configuration type definitions
│   ├── ui.nim            # Windy/Pixie UI implementation
│   ├── task.nim          # Async task management
│   └── utils.nim         # Utility functions
├── mac_dev_cleaner.nim   # Main entry point
└── mac_dev_cleaner.nimble # Package manifest
```

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

## License

MIT License - see LICENSE file for details

