#!/bin/bash

# ============================================================================
# CERTIFICATE REQUIREMENTS:
# ============================================================================
# For DIRECT DISTRIBUTION (outside App Store) - Current setup:
#   - Developer ID Application: Sign the app
#   - Developer ID Installer: Sign the installer package
#
# For MAC APP STORE submission:
#   - "3rd Party Mac Developer Application": Sign the app
#   - "3rd Party Mac Developer Installer": Sign the installer package
#   Create these at: https://developer.apple.com/account/resources/certificates/list
#   - Mac App Distribution (for application)
#   - Mac Installer Distribution (for installer)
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
