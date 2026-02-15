# Cache Configuration Notes

This document describes the cache directories configured for each language/tool in `config/builtin.scfg`.

## Project Caches

### Rust 🦀
- **Binary**: `cargo`
- **Marker**: `Cargo.toml`
- **Cache**: `target/` directory
- **Description**: Rust's build output directory containing compiled binaries, dependencies, and intermediate files.

### Zig ⚡
- **Binary**: `zig`
- **Marker**: `build.zig`
- **Cache**: `zig-cache/`, `zig-out/`
- **Description**: Zig's cache directory and build output directory.

### Swift 🐦
- **Binary**: `swift`
- **Marker**: `Package.swift`
- **Cache**: `.build/`
- **Description**: Swift Package Manager's build directory.

### Gradle 🐘
- **Binary**: `gradle`
- **Marker**: `build.gradle`, `build.gradle.kts`
- **Cache**: `build/`, `.gradle/`
- **Description**: Gradle's build output and local cache directory.

### Maven 🪶
- **Binary**: `mvn`
- **Marker**: `pom.xml`
- **Cache**: `target/`
- **Description**: Maven's build output directory.

### Node.js 📦
- **Binary**: `npm`
- **Marker**: `package.json`
- **Cache**: `node_modules/`
- **Description**: Node.js dependencies directory. Can be very large.

### Composer 🎵
- **Binary**: `composer`
- **Marker**: `composer.json`
- **Cache**: `vendor/`
- **Description**: PHP dependencies directory.

### Flutter 🦋
- **Binary**: `flutter`
- **Marker**: `pubspec.yaml`
- **Cache**: `build/`, `.dart_tool/`
- **Description**: Flutter's build output and Dart tool cache.

### Haskell λ
- **Binary**: `stack`
- **Marker**: `stack.yaml`
- **Cache**: `.stack-work/`
- **Description**: Stack build directory.

### Elixir 💧
- **Binary**: `mix`
- **Marker**: `mix.exs`
- **Cache**: `_build/`, `deps/`
- **Description**: Elixir build output and dependencies.

### Nim 👑
- **Binary**: `nimble`
- **Marker**: `*.nimble`
- **Cache**: `nimcache/`
- **Description**: Nim's compilation cache directory.

### Nimble 📦
- **Binary**: `nimble`
- **Type**: Static
- **Cache**: `~/.nimble/pkgs`, `~/.nimble/pkgcache`
- **Description**: Nimble package manager's global cache.

### Choosenim 🔧
- **Binary**: `choosenim`
- **Type**: Static
- **Cache**: `~/.choosenim`
- **Description**: Nim version manager's installation directory.

### Python 🐍
- **Binary**: `pip`
- **Marker**: `bin/python`, `bin/python3`, `Scripts/python.exe`, `pyvenv.cfg`
- **Type**: Virtualenv detection
- **Description**: Python virtual environments. Detects by looking for Python binaries or pyvenv.cfg files.

### Ruby 💎
- **Binary**: `gem`
- **Type**: Regex
- **Cache**: `~/.rvm/gems/ruby-*/cache`
- **Description**: RVM gem cache directories.

## System Caches

### iOS 📱
- **Type**: Static + Dynamic
- **Cache**:
  - `~/Library/Developer/Xcode/iOS DeviceSupport` - Device support files
  - `~/Library/Developer/Xcode/DerivedData` - Xcode derived data
  - `~/Library/Application Support/iPhone Simulator/*/tmp` - Simulator temp files

### macOS 🖥️
- **Type**: Static + Dynamic
- **Cache**:
  - `~/Library/Caches/` - User caches
  - `~/Library/Developer/Xcode/DerivedData` - Xcode derived data
  - `~/Library/Developer/Xcode/Archives` - Xcode archives
  - `~/Library/Developer/CoreSimulator/Caches` - Simulator caches
  - `~/Library/Caches/com.apple.dt.Xcode` - Xcode cache
  - `~/Library/Containers/*/Data/Library/Caches` - App container caches

## Search Types

### Recursive
Searches the filesystem recursively from a base directory, looking for:
- **Markers**: Files that indicate a project (e.g., `Cargo.toml`)
- **Targets**: Directories to clean (e.g., `target`, `node_modules`)

### Static
Directly specified directories to clean.

### Regex
Uses regular expression patterns to find cache directories.

## Common Skip Directories

These directories are typically skipped during recursive searches (relative to home directory `~`):
- `~/Applications`
- `~/Desktop`
- `~/Documents`
- `~/Downloads`
- `~/Library`
- `~/Movies`
- `~/Music`
- `~/Pictures`
- `~/Public`

## Verification Notes

Based on internet research (2025), the following cache locations have been verified:

### Confirmed Locations
- **Rust**: `target/` directory - Contains build artifacts, dependencies, and intermediate files
- **Node.js**: `node_modules/` - Local npm package dependencies
- **Python**: Virtualenv detected by `pyvenv.cfg` or Python binaries in `bin/` directory
- **Flutter**: `build/` and `.dart_tool/` - Build output and Dart tool cache
- **Maven**: `target/` - Build output directory
- **Gradle**: `build/` and `.gradle/` - Build output and local cache
- **Elixir**: `_build/` and `deps/` - Build output and dependencies
- **Nim**: `nimcache/` - Compilation cache directory
- **Composer**: `vendor/` - PHP dependencies
- **Xcode**: `~/Library/Developer/Xcode/DerivedData` - Derived data and build products

### References
- Rust: Cargo build artifacts go to `target/debug` or `target/release`
- Flutter: CI systems cache `.dart_tool` and `build` directories
- Python: `pyvenv.cfg` contains Python version and base interpreter path
- Gradle: Build cache located at `.gradle/build-cache`
- Nim: `nimcache` can be configured via `nim.cfg`
- Xcode: DerivedData contains build products, indexes, and intermediate files

yarn  


```
rm -rf ~/Library/Caches/Yarn
rm -rf ~/.yarn
rm -rf ~/.config/yarn
```

On macOS, ~/Library/Caches is designed to be deletable. Apple explicitly states apps must tolerate their cache directory being wiped. So scanning it is reasonable for a clean tool.
However, how you scan and clean matters a lot.

📁 What is ~/Library/Caches?



It contains:
* App caches (e.g. com.apple.Safari)
* WebKit / Chromium caches
* Electron app caches
* Temporary media thumbnails
* Shader caches
* Framework caches
Most of it is safe to delete — but not all of it should be deleted blindly.

⚠️ What You Should NOT Do
❌ Don’t delete while app is running
Deleting active cache folders can:
* Crash Electron apps
* Corrupt browser sessions
* Cause infinite re-download loops
❌ Don’t delete system-critical caches blindly
Avoid:
* /Library/Caches (system-wide) without privilege awareness
* Anything owned by root unless your tool is privilege-aware
❌ Don’t recursively nuke everything
Some apps store semi-persistent state inside Caches (bad practice, but common).


## Ruby Gem Cache Directory Locations
### 1. RVM (Ruby Version Manager)
- Location : ~/.rvm/gems/ruby-{version}/cache/
- Pattern : ~/.rvm/gems/ruby-*/cache/
- Example: ~/.rvm/gems/ruby-3.0.0/cache/
- This is what the current config is searching for
### 2. System Ruby (package manager installed)
- Linux (apt/yum) : /var/lib/gems/{ruby-version}/cache/
- macOS (system Ruby) : /Library/Ruby/Gems/{version}/cache/
- macOS (Homebrew) : /opt/homebrew/lib/ruby/gems/*/cache/ (Apple Silicon) or /usr/local/lib/ruby/gems/*/cache/ (Intel)
### 3. rbenv
- Location : ~/.rbenv/versions/{ruby-version}/lib/ruby/gems/*/cache/
- Or: ~/.gem/ruby/{version}/cache/
### 4. chruby / ruby-install
- Location : ~/.gem/ruby/{version}/cache/
- Or: ~/.rubies/{ruby-version}/lib/ruby/gems/*/cache/
### 5. User gem directory (regardless of version manager)
- Location : ~/.gem/ruby/{version}/cache/
- This is the default user gem directory when not using RVM/rbenv
### 6. Bundler cache
- Location : ~/.bundle/cache/
- Or project-specific: {project}/vendor/cache/
### 7. RubyGems default paths
- Cache dir : Usually under the GEM_PATH with structure: {gem_home}/cache/
- Can be found by running: gem env cache or gem env gemdir