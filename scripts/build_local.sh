#!/bin/bash

# ============================================================================
# LOCAL BUILD SCRIPT (for development and testing)
# ============================================================================
# This script builds the app with ad-hoc signing for local development.
# The resulting app will show "downloaded from internet" warning but no
# "unverified developer" warning.
#
# For distribution, use build_pkg.sh with Developer ID certificate.
# ============================================================================

# Build the app (assumes already built via nimble)
if [ ! -d "build/macos/Release/Mac Dev Cleaner.app" ]; then
    echo "Error: build/macos/Release/Mac Dev Cleaner.app not found"
    echo "Please build first: nimble build"
    exit 1
fi

# Ad-hoc sign the app (no Developer ID required)
# -s - means ad-hoc signing (no identity)
# --deep signs all nested binaries
codesign --force --deep --sign - \
    --entitlements "app.entitlements" \
    "build/macos/Release/Mac Dev Cleaner.app"

echo "Build complete: build/macos/Release/Mac Dev Cleaner.app"
echo ""
echo "Note: This build uses ad-hoc signing."
echo "Users will see 'downloaded from internet' warning on first launch."
echo "For distribution, use build_pkg.sh with Developer ID certificate."
