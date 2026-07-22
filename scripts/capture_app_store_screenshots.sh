#!/bin/bash
# Captures the App Store shot list end to end:
#   UI test (deterministic seeded boards) -> xcresult attachments -> captioned PNGs.
#
# Run from the CascadeHex directory:
#   ./scripts/capture_app_store_screenshots.sh
#
# Output: fastlane/screenshot_sources/*.png (raw) and fastlane/screenshots/en-US/*.png (final).
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

# Stable Xcode — ignore whatever beta/Command Line Tools path the parent shell
# inherited. Override deliberately with the task-specific variable when needed.
export DEVELOPER_DIR="${HEXADOT_DEVELOPER_DIR:-/Applications/Xcode-26.6.0.app/Contents/Developer}"

# Pinned by UDID: several runtimes are installed and the same device name resolves
# differently (or not at all) depending on which Xcode is active. `simctl list devices`
# shows the current set if these ever go stale.
IPHONE_SIM="${IPHONE_SIM:-508BDDB5-950B-4DAF-B5C5-5BF2D6428C25}"  # iPhone 16 Plus, iOS 18.5
IPAD_SIM="${IPAD_SIM:-7269A772-91F5-4152-9A8D-33F9A50CF4CD}"      # iPad Pro 13-inch (M5), iOS 26.5

SOURCES="$ROOT/fastlane/screenshot_sources"
WORK="$ROOT/build/screenshot-capture"
rm -rf "$WORK"
mkdir -p "$WORK" "$SOURCES"

capture() {
  local label="$1" destination="$2" orientation="$3"
  local result="$WORK/$label.xcresult"
  local export_dir="$WORK/$label-attachments"

  echo "==> Capturing $label on $destination"
  # NOTE: SWIFT_ACTIVE_COMPILATION_CONDITIONS applies to every target, so DEBUG must be
  # repeated here. Without it the app target loses ScreenshotScenario entirely and
  # -seed-board silently does nothing, producing empty boards.
  xcodebuild test \
    -project CascadeHex.xcodeproj \
    -scheme CascadeHex \
    -destination "$destination" \
    -resultBundlePath "$result" \
    -only-testing:CascadeHexUITests/CascadeHexUITests/testCaptureAppStoreScreenshots \
    SWIFT_ACTIVE_COMPILATION_CONDITIONS="DEBUG APPSTORE_SCREENSHOTS" \
    > "$WORK/$label.log" 2>&1 || {
      echo "xcodebuild failed for $label — tail of $WORK/$label.log:" >&2
      tail -40 "$WORK/$label.log" >&2
      exit 1
    }

  xcrun xcresulttool export attachments --path "$result" --output-path "$export_dir" > /dev/null

  # manifest.json maps each exported file to the name the test gave it.
  python3 - "$export_dir" "$SOURCES" "$orientation" <<'PY'
import json, os, re, shutil, sys
export_dir, sources, prefix = sys.argv[1], sys.argv[2], sys.argv[3]
manifest = json.load(open(os.path.join(export_dir, "manifest.json")))
count = 0
for test in manifest:
    for att in test.get("attachments", []):
        name = (att.get("suggestedHumanReadableName") or "").removesuffix(".png")
        # Xcode appends "_<index>_<UUID>" to the name the test set. Strip it back
        # to the bare slug so the compositor can find the file by name.
        name = re.sub(r"_\d+_[0-9A-Fa-f-]{36}$", "", name)
        exported = att.get("exportedFileName")
        # The test names every shot "NN-slug"; ignore any other attachment.
        if not exported or not re.match(r"^\d\d-", name):
            continue
        dest = os.path.join(sources, f"{prefix}-{name}.png")
        shutil.copyfile(os.path.join(export_dir, exported), dest)
        count += 1
        print("   captured", os.path.basename(dest))
if count == 0:
    raise SystemExit("no screenshot attachments found — did the test run?")
PY
}

capture iphone "platform=iOS Simulator,id=$IPHONE_SIM" iphone
capture ipad   "platform=iOS Simulator,id=$IPAD_SIM"   ipad

echo "==> Compositing captions"
xcrun swift scripts/make_app_store_screenshots.swift

echo "==> Done. Final shots:"
ls -1 "$ROOT/fastlane/screenshots/en-US"
