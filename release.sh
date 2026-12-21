#!/bin/zsh
# Builds dist/SayPill.dmg for other Macs: signed by the publisher and, if a login for it is stored, notarized by Apple.
# Store the login once (asks for an app-specific password):
#   xcrun notarytool store-credentials saypill --team-id GF84T788R2
set -e
cd "$(dirname "$0")"
ID="Developer ID Application: Universal Everything GmbH (GF84T788R2)"
rm -rf dist; mkdir -p dist/disk
OUT=dist/disk ./build.sh universal
codesign --force --options runtime --timestamp --entitlements SayPill.entitlements --sign "$ID" dist/disk/SayPill.app
codesign --verify --strict --deep dist/disk/SayPill.app
ln -s /Applications dist/disk/Applications
hdiutil create -quiet -volname SayPill -srcfolder dist/disk -format UDZO -ov dist/SayPill.dmg
codesign --timestamp --sign "$ID" dist/SayPill.dmg
if [[ "$1" == notarize ]]; then
  xcrun notarytool submit dist/SayPill.dmg --keychain-profile saypill --wait
  xcrun stapler staple dist/SayPill.dmg
  spctl --assess --type open --context context:primary-signature --verbose dist/SayPill.dmg
else
  echo "Not notarized yet: run ./release.sh notarize to send it to Apple."
fi
echo "Built dist/SayPill.dmg"
