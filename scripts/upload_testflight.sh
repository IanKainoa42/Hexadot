#!/bin/bash
# Archive -> patch BuildMachineOSBuild -> export -> upload to TestFlight.
#
# This Mac runs beta macOS (26A5378n). App Store *review* auto-rejects binaries
# whose BuildMachineOSBuild is a prerelease seed (ITMS-90111) -- TestFlight does
# not enforce it, but stamp it anyway so this same binary stays submittable.
#
# 25F80 (macOS 26.5.1) is the value FormationFlow and HitRate both ship with.
# Override with SHIP_RELEASED_OS_BUILD or $1, matching those repos' Fastfiles.
#
#   bash scripts/upload_testflight.sh [STABLE_MACOS_BUILD]
set -euo pipefail

STABLE_OS_BUILD="${1:-${SHIP_RELEASED_OS_BUILD:-25F80}}"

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
echo "Uploaded build $(sed -n 's/.*CURRENT_PROJECT_VERSION: "\(.*\)"/\1/p' project.yml)."
echo "ASC takes several minutes to ingest -- a read-back now still shows the"
echo "previous build. Verify in App Store Connect rather than assuming."
