#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Usage: $0 --platform ios|macos [--destination DEST] [--only-testing TEST] --manual-app NAME --manual-root PATH [--label LABEL]"
  echo ""
  echo "Runs CupcakeDocumentationScreenshotsUITests and writes its captioned"
  echo "screenshots straight into <manual-root>/screenshots/<manual-app>/,"
  echo "in the exact manifest.json shape cupcake-manual's build expects."
  echo ""
  echo "The overview tests use http://127.0.0.1:8002/api/v1/."
  echo "The project history walkthrough tests use the isolated backend on port 8003,"
  echo "signed into as testuser/testuser123."
  exit 1
}

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCHEME="Cupcake"
PLATFORM=""
DESTINATION=""
MANUAL_APP=""
MANUAL_ROOT=""
ONLY_TESTING="CupcakeUITests/CupcakeDocumentationScreenshotsUITests"
LABEL="$(date -u +%Y-%m-%dT%H:%M:%S+0000)"

while [ $# -gt 0 ]; do
  case "$1" in
    --platform) PLATFORM="$2"; shift 2 ;;
    --destination) DESTINATION="$2"; shift 2 ;;
    --only-testing) ONLY_TESTING="$2"; shift 2 ;;
    --manual-app) MANUAL_APP="$2"; shift 2 ;;
    --manual-root) MANUAL_ROOT="$2"; shift 2 ;;
    --label) LABEL="$2"; shift 2 ;;
    *) usage ;;
  esac
done

[ -n "$MANUAL_APP" ] && [ -n "$MANUAL_ROOT" ] || usage

case "$PLATFORM" in
  ios) DESTINATION="${DESTINATION:-platform=iOS Simulator,name=iPhone 17}" ;;
  macos) DESTINATION="${DESTINATION:-platform=macOS}" ;;
  *) usage ;;
esac

OUTPUT_ROOT="$MANUAL_ROOT/screenshots/$MANUAL_APP"
cd "$REPO_ROOT"
mkdir -p "$OUTPUT_ROOT"

XCRESULT_DIR="$(mktemp -d)"
XCRESULT="$XCRESULT_DIR/documentation_screenshots.xcresult"

echo "=== Running $ONLY_TESTING on $PLATFORM ($DESTINATION) ==="
echo "Result bundle: $XCRESULT"
xcodebuild test -scheme "$SCHEME" -destination "$DESTINATION" \
  -parallel-testing-enabled NO \
  "-only-testing:$ONLY_TESTING" \
  -resultBundlePath "$XCRESULT"

echo "=== Writing manual manifest to $OUTPUT_ROOT ==="
ATTACHMENT_DIR="$(mktemp -d)"
xcrun xcresulttool export attachments --path "$XCRESULT" --output-path "$ATTACHMENT_DIR"

python3 - "$ATTACHMENT_DIR/manifest.json" "$ATTACHMENT_DIR" "$OUTPUT_ROOT" "$LABEL" <<'PYEOF'
import json
import re
import shutil
import sys
from pathlib import Path

attachment_manifest_path, attachment_dir, output_root, label = sys.argv[1:5]
attachment_dir = Path(attachment_dir)
output_root = Path(output_root)

with open(attachment_manifest_path) as f:
    entries = json.load(f)

captions = {}
pngs = {}
for entry in entries:
    for attachment in entry["attachments"]:
        suggested = attachment["suggestedHumanReadableName"]
        exported = attachment["exportedFileName"]
        if suggested.startswith("captions_") and exported.endswith(".json"):
            with open(attachment_dir / exported) as cf:
                captions.update(json.load(cf))
            continue
        match = re.match(r"^(.+)_\d+_[0-9A-Fa-f-]{36}\.png$", suggested)
        if match:
            pngs[match.group(1)] = exported

screenshots = []
for attachment_name, shot in captions.items():
    source = pngs.get(attachment_name)
    if source is None:
        print(f"warning: no screenshot file found for {attachment_name!r}", file=sys.stderr)
        continue
    lineup, name = shot["lineup"], shot["name"]
    dest_dir = output_root / lineup
    dest_dir.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(attachment_dir / source, dest_dir / f"{name}.png")
    screenshots.append({"name": name, "lineup": lineup, "file": f"{lineup}/{name}.png", "caption": shot["caption"]})

manifest_path = output_root / "manifest.json"
existing = {"screenshots": []}
if manifest_path.is_file():
    existing = json.loads(manifest_path.read_text())
by_file = {s["file"]: s for s in existing.get("screenshots", [])}
for s in screenshots:
    by_file[s["file"]] = s

manifest_path.write_text(json.dumps({"label": label, "screenshots": list(by_file.values())}, indent=2))
print(f"Wrote {len(screenshots)} screenshot(s) into {output_root}, manifest now has {len(by_file)} total")
PYEOF

rm -rf "$ATTACHMENT_DIR" "$XCRESULT_DIR"

echo "=== Done ==="
