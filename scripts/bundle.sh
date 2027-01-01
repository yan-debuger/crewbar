#!/bin/sh
# Builds Crewbar.app into the folder given as $1 (default: ./dist).
set -e
cd "$(dirname "$0")/.."
out="${1:-dist}"; tmp="${CREWBAR_BUILD:-.build}"
sign="${CREWBAR_SIGN:--}"; arch=""; hard=""                # your certificate's name, or nothing for a build that stays on this Mac
if [ "$sign" != "-" ]; then hard="--options runtime --timestamp"; fi                        # ready to be notarized
if [ "$sign" != "-" ] || [ -n "$CREWBAR_BOTH" ]; then arch="--arch arm64 --arch x86_64"; fi          # to give away: both kinds of Mac
swift build -c release $arch --scratch-path "$tmp"
bin="$(swift build -c release $arch --scratch-path "$tmp" --show-bin-path)/Crewbar"
app="$out/Crewbar.app"; rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Crewbar"; cp "$(dirname "$bin")/crewbar-ask" "$app/Contents/MacOS/crewbar-ask"
set="$tmp/Crewbar.iconset"; rm -rf "$set"; mkdir -p "$set"; "$bin" --icon "$set/full.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$set/full.png" --out "$set/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$set/full.png" --out "$set/icon_${s}x${s}@2x.png" >/dev/null
done
cp "$set/icon_512x512@2x.png" "$tmp/icon.png"; rm "$set/full.png"
iconutil -c icns "$set" -o "$app/Contents/Resources/Crewbar.icns"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Crewbar</string>
<key>CFBundleIdentifier</key><string>com.yandebuger.crewbar</string>
<key>CFBundleName</key><string>Crewbar</string>
<key>CFBundleIconFile</key><string>Crewbar</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>To go straight to the terminal tab where an agent is waiting for you.</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>com.yandebuger.crewbar</string><key>CFBundleURLSchemes</key><array><string>crewbar</string></array></dict></array>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
</dict></plist>
P
ext="$app/Contents/PlugIns/CrewbarWidget.appex"; mkdir -p "$ext/Contents/MacOS"
cp "$(dirname "$bin")/CrewbarWidget" "$ext/Contents/MacOS/CrewbarWidget"
sed -e 's|<string>Crewbar</string>|<string>CrewbarWidget</string>|g; s|com.yandebuger.crewbar<|com.yandebuger.crewbar.widget<|; s|>APPL<|>XPC!<|; /LSUIElement/d; /NSAppleEventsUsageDescription/d; /CFBundleURLTypes/d; /CFBundleIconFile/d' \
  -e 's|^</dict></plist>|<key>CFBundleDisplayName</key><string>Crewbar</string><key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict></dict></plist>|' "$app/Contents/Info.plist" > "$ext/Contents/Info.plist"
strip -S -x "$app/Contents/MacOS/Crewbar" "$app/Contents/MacOS/crewbar-ask" "$ext/Contents/MacOS/CrewbarWidget"          # they carry the folder names of the Mac that built them
codesign --force $hard --sign "$sign" --entitlements scripts/widget.entitlements "$ext"
codesign --force $hard --sign "$sign" --identifier com.yandebuger.crewbar.ask "$app/Contents/MacOS/crewbar-ask"
codesign --force $hard --sign "$sign" "$app"
echo "$app"
