#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_ROOT="${1:-$REPO_ROOT/AppStoreAssets}"
SCHEME="Cupcake"

declare -a DESTINATIONS=(
  "iphone-6.9in|id=AA9BD65A-0BF1-422E-8673-C9380FD92057"
  "ipad-13in|id=CBECA143-5832-491B-BDEB-B9413C47A56D"
)

declare -a TEST_METHODS=(
  "testAppStoreDemoScreenshotTour"
  "testAnnotationExamplesScreenshotFlow"
  "testCreateReusableMetadataTemplateFromSchemaScreenshotFlow"
  "testOrganismTypeaheadFavouriteDisplayNameScreenshotFlow"
)

cd "$REPO_ROOT"

export_attachments() {
  local xcresult="$1"
  local final_dir="$2"

  if [ ! -d "$xcresult" ]; then
    echo "No xcresult produced at $xcresult, skipping export"
    return
  fi

  local attachment_dir
  attachment_dir="$(mktemp -d)"
  xcrun xcresulttool export attachments --path "$xcresult" --output-path "$attachment_dir"
  mkdir -p "$final_dir"

  python3 - "$attachment_dir/manifest.json" "$attachment_dir" "$final_dir" <<'PYEOF'
import json
import re
import shutil
import sys

manifest_path, attachment_dir, final_dir = sys.argv[1:4]

with open(manifest_path) as f:
    data = json.load(f)

for entry in data:
    for attachment in entry["attachments"]:
        name = attachment["suggestedHumanReadableName"]
        exported = attachment["exportedFileName"]
        if re.match(r"^\d{2}_", name):
            screenshot_name = name.split("_0_")[0]
            shutil.copyfile(f"{attachment_dir}/{exported}", f"{final_dir}/{screenshot_name}.png")

PYEOF

  rm -rf "$attachment_dir"
}

video_slug() {
  local method="$1"
  method="${method#test}"
  method="${method%ScreenshotFlow}"
  method="${method%ScreenshotTour}"
  python3 -c "
import re, sys
words = re.findall(r'[A-Z][a-z0-9]*', sys.argv[1])
print('_'.join(w.lower() for w in words) or 'preview')
" "$method"
}

for entry in "${DESTINATIONS[@]}"; do
  SLUG="${entry%%|*}"
  DEST="${entry##*|}"
  DEVICE_UDID="${DEST#id=}"
  FINAL_DIR="$OUTPUT_ROOT/$SLUG"

  echo "=== $SLUG ($DEST) ==="
  xcrun simctl boot "$DEVICE_UDID" 2>/dev/null || true
  rm -rf "$FINAL_DIR"
  mkdir -p "$FINAL_DIR"

  xcodebuild build-for-testing -scheme "$SCHEME" -destination "$DEST" \
    -only-testing:CupcakeUITests/CupcakeAppStoreScreenshotUITests

  for METHOD in "${TEST_METHODS[@]}"; do
    echo "--- $SLUG :: $METHOD ---"
    XCRESULT="$OUTPUT_ROOT/${SLUG}-${METHOD}.xcresult"
    rm -rf "$XCRESULT"

    SLUGGED_NAME="$(video_slug "$METHOD")"
    VIDEO_OUT="$FINAL_DIR/preview_source_${SLUGGED_NAME}.mp4"
    rm -f "$VIDEO_OUT"
    xcrun simctl io "$DEVICE_UDID" recordVideo --codec=h264 "$VIDEO_OUT" &
    RECORD_PID=$!
    sleep 2

    xcodebuild test-without-building -scheme "$SCHEME" -destination "$DEST" \
      -only-testing:"CupcakeUITests/CupcakeAppStoreScreenshotUITests/${METHOD}" \
      -resultBundlePath "$XCRESULT" || true

    kill -INT "$RECORD_PID" 2>/dev/null || true
    wait "$RECORD_PID" 2>/dev/null || true

    export_attachments "$XCRESULT" "$FINAL_DIR"
    rm -rf "$XCRESULT"
  done

  echo "Exported to $FINAL_DIR:"
  ls -la "$FINAL_DIR"
done

echo "Done. Assets in $OUTPUT_ROOT"
