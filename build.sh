#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"
BUILD="$ROOT/.build"
APP="$ROOT/Nova Launcher.app"
mkdir -p "$BUILD" "$APP/Contents/MacOS" "$APP/Contents/Resources"
echo "Building Nova Launcher for $(uname -m)…"
swiftc -swift-version 5 -O -target "$(uname -m)-apple-macosx14.0" \
  -module-cache-path "$BUILD/ModuleCache" \
  -Xcc -fmodules-cache-path="$BUILD/ClangModuleCache" \
  -framework SwiftUI -framework AppKit -framework CoreText -framework UniformTypeIdentifiers -framework MetalKit -framework WebKit -Xlinker -weak_framework -Xlinker FoundationModels \
  Sources/*.swift -o "$APP/Contents/MacOS/NovaLauncher"
cp Info.plist "$APP/Contents/Info.plist"
rm -rf "$APP/Contents/Resources/Presets"
ditto Resources/Presets "$APP/Contents/Resources/Presets"
ditto Resources/StudioKit "$APP/Contents/Resources/StudioKit"
ditto Resources/Opening "$APP/Contents/Resources/Opening"
rm -rf "$APP/Contents/Resources/Social"
for part in public Supabase; do ditto "Resources/Social/$part" "$APP/Contents/Resources/Social/$part"; done
swiftc Tools/make-icon.swift -o "$BUILD/make-icon"
"$BUILD/make-icon" "$BUILD/icon.png"
mkdir -p "$BUILD/Nova.iconset"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$BUILD/icon.png" --out "$BUILD/Nova.iconset/icon_"$size"x"$size".png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$BUILD/icon.png" --out "$BUILD/Nova.iconset/icon_"$size"x"$size"@2x.png" >/dev/null
done
iconutil -c icns "$BUILD/Nova.iconset" -o "$APP/Contents/Resources/Nova.icns"
plutil -lint "$APP/Contents/Info.plist"
# Finder marks the app in this folder, and signing refuses such marks. So it is signed in a folder of its own.
OUT="$APP"; APP="$(mktemp -d)/Nova Launcher.app"
ditto --norsrc --noextattr "$OUT" "$APP"
# Releases are signed with Nova's own key, so macOS keeps Accessibility permission across updates. Other builds are ad-hoc signed.
KEY="$HOME/.nova-signing"
if [ -f "$KEY/nova.keychain-db" ]; then
  security unlock-keychain -p "$(<"$KEY/password")" "$KEY/nova.keychain-db"
  # This HOME only lists the signing keychain, so your own keychain list is left alone.
  HOME="$KEY/home" codesign --force --keychain "$KEY/nova.keychain-db" --sign "Nova Launcher Signing" "$APP"
else
  codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"
rm -rf "$OUT"
mv "$APP" "$OUT"
echo "Built $OUT"
