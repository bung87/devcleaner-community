#!/bin/bash

# ============================================================================
# LOCAL BUILD SCRIPT (for development and testing)
# ============================================================================
# This script builds the app WITHOUT App Sandbox for full file system access.
# Uses ad-hoc signing (no Developer ID required).
#
# The app will show "downloaded from internet" warning but no
# "unverified developer" warning.
#
# For distribution with Developer ID, use build_pkg.sh
# ============================================================================

# Build the app (assumes already built via nimble)
if [ ! -d "build/macos/Release/DevCleaner.app" ]; then
    echo "Error: build/macos/Release/DevCleaner.app not found"
    echo "Please build first: nimble build"
    exit 1
fi

# Ad-hoc sign the app WITHOUT Sandbox
# -s - means ad-hoc signing (no identity)
# --deep signs all nested binaries
# --options runtime enables Hardened Runtime (recommended even for ad-hoc)
codesign --force --options runtime --deep --sign - \
    --entitlements "app_no_sandbox.entitlements" \
    "build/macos/Release/DevCleaner.app"

echo "Build complete: build/macos/Release/DevCleaner.app"
echo ""
echo "Note: This build uses ad-hoc signing WITHOUT App Sandbox."
echo "This allows full file system access for the cleaning tool."
echo ""
echo "Users will see 'downloaded from internet' warning on first launch."
echo "To bypass: Right-click app > Open, then click Open in dialog."
echo ""
echo "For distribution with Developer ID, use build_pkg.sh"
