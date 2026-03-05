#!/bin/bash

# ============================================================================
# RELEASE BUILD SCRIPT (for distribution outside App Store)
# ============================================================================
# USAGE:
#   export SIGNING_IDENTITY="Developer ID Application: Your Name (TEAM_ID)"
#   export INSTALLER_SIGNING_IDENTITY="Developer ID Installer: Your Name (TEAM_ID)"
#   ./scripts/build_pkg.sh
#
# CODESIGN OPTIONS:
#   --force: Replace any existing signature
#   --options runtime: Enable Hardened Runtime (required for notarization)
#   --deep: Sign all nested binaries and frameworks
#   --sign: Specify the signing identity
#   --entitlements: Apply entitlements from plist file
#
# NOTE: This script is for direct distribution, NOT App Store
# ============================================================================

# Sign the app with entitlements first (required for App Sandbox)
codesign --force --options runtime --deep --sign "3rd Party Mac Developer Application: zhou peng (3X87QE2S97)" \
  --entitlements "app.entitlements" \
  "build/macos/Release/Mac Dev Cleaner.app"

# Then build the installer package
productbuild \
  --component "build/macos/Release/Mac Dev Cleaner.app" /Applications \
  --sign "3rd Party Mac Developer Installer: zhou peng (3X87QE2S97)" \
  --product "build/macos/Release/Mac Dev Cleaner.app/Contents/Info.plist" \
  "Mac Dev Cleaner.pkg"
