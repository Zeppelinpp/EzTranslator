#!/bin/bash
set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

INSTALL_PATH="/Applications/FloatTranslator.app"
APP_VERSION="1.1.1"
BUILD_NUMBER="3"
MINIMUM_MACOS_VERSION="15.2"
SIGNING_FILE="$HOME/Library/Application Support/FloatTranslator/build-signing-identity"
GENERATED_DIR="$SCRIPT_DIR/GeneratedAssets"
ICONSET_DIR="$GENERATED_DIR/AppIcon.iconset"

require_signing_identity() {
  local fingerprint="$1"

  if [[ ! "$fingerprint" =~ ^[[:xdigit:]]{40}$ ]]; then
    echo "Expected a certificate fingerprint from: security find-identity -v -p codesigning" >&2
    return 1
  fi

  if ! security find-identity -v -p codesigning | awk -v wanted="$fingerprint" '
    $1 ~ /^[0-9]+\)$/ && toupper($2) == toupper(wanted) { found = 1 }
    END { exit !found }
  '; then
    echo "Signing identity $fingerprint is unavailable in your Keychain. See docs/installation.md to restore or select an identity." >&2
    return 1
  fi
}

if [[ "${1:-}" == "--set-signing-identity" && "$#" -eq 2 ]]; then
  require_signing_identity "$2"
  (
    umask 077
    mkdir -p "$(dirname "$SIGNING_FILE")"
    printf '%s\n' "$2" > "$SIGNING_FILE"
  )
  echo "Saved signing identity for future builds: $2"
  exit 0
fi

if [[ "$#" -ne 0 ]]; then
  echo "Usage: $0 [--set-signing-identity CERTIFICATE_FINGERPRINT]" >&2
  exit 1
fi

SIGNING_IDENTITY="${FLOAT_TRANSLATOR_SIGNING_IDENTITY:-}"
if [[ -z "$SIGNING_IDENTITY" ]]; then
  if [[ ! -f "$SIGNING_FILE" ]]; then
    printf '%s\n' "No signing identity configured." \
      "Run security find-identity -v -p codesigning, then ./build.sh --set-signing-identity CERTIFICATE_FINGERPRINT." \
      "See README.md for a first build, or docs/installation.md to create an identity." >&2
    exit 1
  fi
  IFS= read -r SIGNING_IDENTITY < "$SIGNING_FILE"
  require_signing_identity "$SIGNING_IDENTITY"
fi

BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/floattranslator.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT
APP_PATH="$BUILD_DIR/FloatTranslator.app"
mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"

echo "🔨 Building FloatTranslator..."

swift Scripts/generate_assets.swift "$GENERATED_DIR"

rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

sips -z 16 16 "$GENERATED_DIR/AppIcon-1024.png" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
sips -z 32 32 "$GENERATED_DIR/AppIcon-1024.png" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$GENERATED_DIR/AppIcon-1024.png" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
sips -z 64 64 "$GENERATED_DIR/AppIcon-1024.png" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$GENERATED_DIR/AppIcon-1024.png" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
sips -z 256 256 "$GENERATED_DIR/AppIcon-1024.png" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$GENERATED_DIR/AppIcon-1024.png" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
sips -z 512 512 "$GENERATED_DIR/AppIcon-1024.png" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$GENERATED_DIR/AppIcon-1024.png" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
cp "$GENERATED_DIR/AppIcon-1024.png" "$ICONSET_DIR/icon_512x512@2x.png"

iconutil -c icns "$ICONSET_DIR" -o "$GENERATED_DIR/AppIcon.icns"

sources=()
while IFS= read -r -d '' source; do
  sources+=("$source")
done < <(find Sources -type f -name '*.swift' -print0)

swiftc -o "$APP_PATH/Contents/MacOS/FloatTranslator" "${sources[@]}" \
  -target "$(uname -m)-apple-macosx$MINIMUM_MACOS_VERSION" \
  -framework Cocoa \
  -framework SwiftUI \
  -framework ApplicationServices \
  -framework ScreenCaptureKit \
  -framework Vision \
  -O

cp "$GENERATED_DIR/AppIcon.icns" "$APP_PATH/Contents/Resources/"
cp "$GENERATED_DIR/StatusBarIconTemplate.png" "$APP_PATH/Contents/Resources/"

# Create Info.plist
cat > "$APP_PATH/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>FloatTranslator</string>
    <key>CFBundleIdentifier</key>
    <string>com.floattranslator.app</string>
    <key>CFBundleName</key>
    <string>FloatTranslator</string>
    <key>CFBundleDisplayName</key>
    <string>FloatTranslator</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$APP_VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>$MINIMUM_MACOS_VERSION</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign "$SIGNING_IDENTITY" "$APP_PATH"
codesign --verify --deep --strict "$APP_PATH"

rm -rf "$INSTALL_PATH"
mv "$APP_PATH" "$INSTALL_PATH"

echo "✅ Installed and signed: $INSTALL_PATH"

if [[ "$SIGNING_IDENTITY" == "-" ]]; then
  printf '%s\n' "Ad hoc signing: macOS may reject Screen Recording and Accessibility grants from the previous build." \
    "If access is already on in System Settings, see docs/installation.md to regrant access to this build." >&2
fi
