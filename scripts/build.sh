#!/bin/zsh
# Builds "build/Clip History.app". Uses its own build folder so it can run alongside the tests.
set -e
cd "${0:A:h}/.."
app="build/Clip History.app"
rm -rf "$app" build/AppIcon.iconset
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swift scripts/icon.swift build/AppIcon.iconset &
swift build -c release --scratch-path .build-release --product ClipHistory
wait $!
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp .build-release/release/ClipHistory "$app/Contents/MacOS/ClipHistory"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.cliphistory</string>
  <key>CFBundleName</key><string>Clip History</string>
  <key>CFBundleExecutable</key><string>ClipHistory</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app" && echo "Built $app"
