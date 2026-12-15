#!/bin/zsh
# Builds build/Earshare.app. Pass --install to put it in /Applications instead,
# or --dmg to make release/Earshare.dmg for other people to download.
set -euo pipefail
cd "${0:A:h}"
swift build -c release --product Earshare
app=build/Earshare.app
rm -rf build
mkdir -p $app/Contents/{MacOS,Resources}
cp .build/release/Earshare $app/Contents/MacOS/
swift scripts/icon.swift build/icon.iconset
iconutil -c icns build/icon.iconset -o $app/Contents/Resources/AppIcon.icns
cat > $app/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.adambroadbent.earshare</string>
<key>CFBundleName</key><string>Earshare</string>
<key>CFBundleExecutable</key><string>Earshare</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.entertainment</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSBluetoothAlwaysUsageDescription</key><string>Earshare uses Bluetooth to find and connect your paired headphones.</string>
</dict></plist>
P
# A stable signature keeps the Bluetooth permission between builds; fall back to ad hoc.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
# An Apple Development signature contains your Apple ID email and means nothing on other
# Macs, so downloads are signed ad hoc unless there's a Developer ID certificate.
if [[ "${1:-}" == --dmg ]]; then
  identity=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')
  strip -S -x $app/Contents/MacOS/Earshare
fi
codesign --force --sign "${identity:--}" $app
if [[ "${1:-}" == --install ]]; then
  # Move rather than copy, so Spotlight and Launchpad only ever show one Earshare.
  rm -rf /Applications/Earshare.app
  mv $app /Applications/Earshare.app
  rm -rf build
  echo "Installed in /Applications"
elif [[ "${1:-}" == --dmg ]]; then
  mkdir -p build/dmg release
  mv $app build/dmg/
  ln -s /Applications build/dmg/Applications
  hdiutil create -quiet -ov -volname Earshare -srcfolder build/dmg -format UDZO release/Earshare.dmg
  rm -rf build
  echo "Built $PWD/release/Earshare.dmg"
else
  echo "Built $PWD/$app"
fi
