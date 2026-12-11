#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
mkdir -p /tmp/godot_home
export HOME=/tmp/godot_home

VISUAL=false
if [[ "${1:-}" == "--visual" ]]; then
  VISUAL=true
fi

echo "==> Tier 1: Godot class cache import & GDScript static parse check"
godot --headless --path . --import

while IFS= read -r -d '' gd_file; do
  rel_path="${gd_file#./}"
  echo "  Checking res://$rel_path"
  check_out="$(godot --headless --path . --check-only --script "res://$rel_path" 2>&1)"
  if echo "$check_out" | grep -qE "SCRIPT ERROR:|Parse Error:|ERROR: Failed to load script"; then
    echo "$check_out"
    echo "ERROR: Static parse check failed for res://$rel_path" >&2
    exit 1
  fi
done < <(find core game tests tools -name '*.gd' -print0 2>/dev/null)

echo "==> Tier 1b: Python uv environment, JSON & schema validation"
uv run --directory tools python validate_data.py
if [[ -f tools/asset_pipeline/validate_assets.py ]]; then
  uv run --directory tools python asset_pipeline/validate_assets.py
fi
if compgen -G "tools/test_*.py" > /dev/null; then
  uv run --directory tools python -m unittest discover -s . -p "test_*.py" -v
fi

echo "==> Tier 2: Headless GUT unit & 50 Hz simulation test suite"
if compgen -G "tests/test_*.gd" > /dev/null; then
  gut_out="$(godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit 2>&1)"
  echo "$gut_out"
  if echo "$gut_out" | grep -qE "Nothing was run|SCRIPT ERROR:|Failed to load script|Failing tests:"; then
    echo "ERROR: GUT test suite did not execute cleanly." >&2
    exit 1
  fi
fi

if [[ -f tools/audio_pipeline/validate_audio.py ]]; then
  echo "==> Tier 2b: Audio asset validation"
  uv run --directory tools python audio_pipeline/validate_audio.py
fi

verify_png() {
  local png_path="$1"
  uv run --directory tools python - "$png_path" <<'PY'
import sys
from PIL import Image, ImageStat

img_path = sys.argv[1]
img = Image.open(img_path).convert("RGB")
w, h = img.size
assert (w, h) == (1280, 720), f"Unexpected screenshot resolution: {w}x{h}"
stat = ImageStat.Stat(img)
stddev_sum = sum(stat.stddev)
assert stddev_sum > 1.0, f"Screenshot appears blank/uniform (stddev_sum={stddev_sum:.3f})"
print(f"Visual QA image OK: {img_path} ({w}x{h}, stddev_sum={stddev_sum:.2f})")
PY
}

if [[ "$VISUAL" == true ]]; then
  echo "==> Tier 3: Metal visual screenshot capture (non-headless)"
  mkdir -p _verify
  if [[ -f game/jetpac_game.tscn ]]; then
    godot --path . --resolution 1280x720 -s tools/capture_frame.gd -- res://game/jetpac_game.tscn _verify/title.png 20
    verify_png "$ROOT_DIR/_verify/title.png"
    JETPAC_AUTOSTART=1 JETPAC_LEVEL=0 godot --path . --resolution 1280x720 -s tools/capture_frame.gd -- res://game/jetpac_game.tscn _verify/level1.png 30
    verify_png "$ROOT_DIR/_verify/level1.png"
    JETPAC_AUTOSTART=1 JETPAC_LEVEL=7 godot --path . --resolution 1280x720 -s tools/capture_frame.gd -- res://game/jetpac_game.tscn _verify/level8_frogs.png 30
    verify_png "$ROOT_DIR/_verify/level8_frogs.png"
  fi
fi

echo "==> Verification passed!"
