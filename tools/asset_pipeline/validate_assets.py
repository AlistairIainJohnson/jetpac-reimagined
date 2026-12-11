#!/usr/bin/env python3
"""Validate all generated HD sprites against assets/asset_manifest.json."""
import json
import sys
from pathlib import Path
from PIL import Image, ImageStat

ROOT = Path(__file__).resolve().parent.parent.parent
MANIFEST_PATH = ROOT / "assets" / "asset_manifest.json"
SPRITE_DIR = ROOT / "assets" / "sprites"


def main() -> int:
    if not MANIFEST_PATH.exists():
        print(f"ERROR: Missing {MANIFEST_PATH}", file=sys.stderr)
        return 1
    data = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    sprites = data.get("sprites", {})
    assert len(sprites) >= 30, f"Expected >= 30 sprites, found {len(sprites)}"

    for name, meta in sprites.items():
        png_path = SPRITE_DIR / f"{name}.png"
        assert png_path.exists(), f"Missing sprite PNG: {png_path}"
        img = Image.open(png_path).convert("RGBA")
        assert (img.width, img.height) == (meta["width"], meta["height"]), (
            f"Size mismatch for {name}: {(img.width, img.height)} != {(meta['width'], meta['height'])}"
        )
        stat = ImageStat.Stat(img)
        assert sum(stat.stddev) > 1.0, f"Sprite {name} appears blank"

    print(f"Asset validation OK: {len(sprites)} HD sprites verified.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
