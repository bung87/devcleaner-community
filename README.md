# DevCleaner

A fast, lightweight development cache cleaner, rewritten in Nim.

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
  - User caches
  - Old node_modules directories
  - Python virtual environments
  - Ruby gem caches

- **Modern UI** - Built with [GLFW](https://www.glfw.org/) and [NanoVG](https://github.com/memononen/nanovg) for smooth, native performance

- **Configurable** - All cleaning rules defined in a single [scfg](https://github.com/heuer/scfg-nim) config file

## Installation

### Prerequisites

- macOS 10.14+
- [Nim](https://nim-lang.org/) 2.0.0+

### Build from Source

```bash
# Clone the repository
git clone https://github.com/yourusername/DevCleaner.git
cd DevCleaner

# Install dependencies
nimble install

# Build release version
nimble build -d:release

# Run
./devcleaner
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
    bin npm
    search {
        type recursive
        base "~"
        markers package.json
        target node_modules
        skip_dirs ~/Applications ~/Desktop ~/Movies ~/Music ~/Pictures ~/Public
        skip_hidden true
    }
}

project python {
    bins python python3
    search {
        type recursive
        base "~"
        markers bin/python bin/python3 Scripts/python.exe pyvenv.cfg
        targets bin lib include share
        skip_dirs ~/Applications ~/Desktop ~/Movies ~/Music ~/Pictures ~/Public
        allow_hidden .venv .env
        skip_hidden true
    }
}
```

## Project Structure

```
DevCleaner/
├── config/
│   └── builtin.scfg      # Cleaning rules configuration
├── src/
│   ├── devcleaner/       # Source modules
│   │   ├── types.nim     # Configuration type definitions
│   │   ├── ui.nim        # GLFW/NanoVG UI implementation
│   │   ├── task.nim      # Async task management
│   │   └── utils.nim     # Utility functions
│   └── devcleaner.nim    # Main entry point
└── devcleaner.nimble     # Package manifest
```

## License

MIT License - See LICENSE file for details
