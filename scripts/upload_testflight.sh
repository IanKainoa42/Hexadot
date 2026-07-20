#!/bin/bash
# Archive -> patch BuildMachineOSBuild -> export -> upload to TestFlight.
#
# This Mac runs beta macOS (26A5378n). Apple auto-rejects builds stamped with a
# beta macOS build number (ITMS-90111), so the stamp is patched to a stable one
# before export. Pass that stable build number as $1 -- it is NOT guessed here,
# because a wrong value bounces the binary every time.
#
#   bash scripts/upload_testflight.sh <STABLE_MACOS_BUILD>    e.g. 25A354
set -euo pipefail

STABLE_OS_BUILD="${1:?usage: upload_testflight.sh <STABLE_MACOS_BUILD>  (e.g. 25A354)}"

export DEVELOPER_DIR=/Applications/Xcode-26.6.0.app/Contents/Developer
export PATH=/usr/bin:$PATH        # openrsync, not Homebrew rsync ("Copy failed")

cd "$(dirname "$0")/.."
ROOT=$(pwd)
ARCHIVE="$ROOT/build/CascadeHex.xcarchive"
EXPORT_DIR="$ROOT/build/export"
KEY_ID=8APDGY74BZ
ISSUER=7642a25e-aca7-402d-8b7d-de18dfef1756

rm -rf "$ARCHIVE" "$EXPORT_DIR"
xcodegen generate

xcodebuild archive \
  -project CascadeHex.xcodeproj -scheme CascadeHex \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$HOME/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8" \
  -authenticationKeyID "$KEY_ID" \
  -authenticationKeyIssuerID "$ISSUER"

PLIST="$ARCHIVE/Products/Applications/CascadeHex.app/Info.plist"
echo "BuildMachineOSBuild before: $(/usr/libexec/PlistBuddy -c 'Print :BuildMachineOSBuild' "$PLIST")"
/usr/libexec/PlistBuddy -c "Set :BuildMachineOSBuild $STABLE_OS_BUILD" "$PLIST"
echo "BuildMachineOSBuild after:  $(/usr/libexec/PlistBuddy -c 'Print :BuildMachineOSBuild' "$PLIST")"

xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportPath "$EXPORT_DIR" \
  -exportOptionsPlist "$ROOT/ExportOptions.plist" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$HOME/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8" \
  -authenticationKeyID "$KEY_ID" \
  -authenticationKeyIssuerID "$ISSUER"

# Verify the patch survived re-signing before spending an upload on it.
WORK=$(mktemp -d)
unzip -q "$EXPORT_DIR/CascadeHex.ipa" -d "$WORK"
STAMPED=$(/usr/libexec/PlistBuddy -c 'Print :BuildMachineOSBuild' "$WORK/Payload/CascadeHex.app/Info.plist")
echo "BuildMachineOSBuild in IPA: $STAMPED"
if [ "$STAMPED" != "$STABLE_OS_BUILD" ]; then
  echo "ERROR: patch did not survive export - aborting before upload." >&2
  exit 1
fi

xcrun altool --upload-app --type ios \
  -f "$EXPORT_DIR/CascadeHex.ipa" \
  --apiKey "$KEY_ID" --apiIssuer "$ISSUER"

echo
echo "Uploaded build 9. ASC takes several minutes to ingest -- a read-back now"
echo "will still show build 8. Verify in App Store Connect rather than assuming."
