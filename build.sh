#!/bin/zsh
# Baut Lawine.app in diesen Ordner
set -e
cd "$(dirname "$0")"
swift build -c release
A=Lawine.app; rm -rf $A; mkdir -p $A/Contents/MacOS $A/Contents/Resources/audio
[[ -d audio/voice ]] && cp -R audio/voice $A/Contents/Resources/audio/
cp audio/*.wav audio/*.m4a $A/Contents/Resources/audio/
cp art/titel.jpg LICENSE $A/Contents/Resources/
cp .build/release/Lawine $A/Contents/MacOS/
cat > $A/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Lawine</string><key>CFBundleIdentifier</key><string>local.lawine.game</string>
<key>CFBundleDevelopmentRegion</key><string>de</string><key>CFBundleLocalizations</key><array><string>de</string><string>en</string></array>
<key>CFBundleName</key><string>Lawine</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.1</string><key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/><key>LSApplicationCategoryType</key><string>public.app-category.sports-games</string>
</dict></plist>
P
codesign --force --sign - $A
echo "Fertig: $PWD/$A"
