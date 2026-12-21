#!/bin/zsh
# Builds SayPill.app in this folder.  ./build.sh universal  also includes Intel Macs.  OUT=<folder>  puts it somewhere else.
set -e
cd "$(dirname "$0")"
swift build -c release --product SayPill
APP="${OUT:-.}/SayPill.app"; A="$APP/Contents"; mkdir -p "$A/MacOS" "$A/Resources"
if [[ "$1" == universal ]]; then
  swift build -c release --product SayPill --arch x86_64 --scratch-path .build-intel
  lipo -create .build/release/SayPill .build-intel/release/SayPill -output "$A/MacOS/SayPill"
else
  cp .build/release/SayPill "$A/MacOS/SayPill"
fi
cp Icon.icns "$A/Resources/"
rm -rf "$A/Resources/Licenses"; mkdir -p "$A/Resources/Licenses"; cp Licenses/Apache-2.0.txt LICENSE.md NOTICE.md "$A/Resources/Licenses/"
cat > "$A/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SayPill</string><key>CFBundleIdentifier</key><string>io.universaleverything.saypill</string>
<key>CFBundleName</key><string>SayPill</string><key>CFBundleIconFile</key><string>Icon</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.1</string><key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string><key>LSUIElement</key><true/>
<key>NSHumanReadableCopyright</key><string>© 2026 Universal Everything GmbH</string>
<key>NSMicrophoneUsageDescription</key><string>SayPill turns your speech into text on this Mac. Audio is never saved or sent anywhere.</string>
</dict></plist>
P
# A stable certificate lets macOS remember the permissions after a rebuild.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${ID:--}" "$APP"
echo "Built $APP"
