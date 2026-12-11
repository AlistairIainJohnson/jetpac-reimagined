#!/usr/bin/env python3
"""Generate tangent-space 2D normal maps (*_n.png) from rendered HD sprite alpha/luminance
for Jetman, U1-U4 rockets, and platforms so Godot's PointLight2D casts real-time rim-light.
"""
import sys
from pathlib import Path
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter

ROOT = Path(__file__).resolve().parent.parent.parent
SPRITE_DIR = ROOT / "assets" / "sprites"

TARGETS = (
    ["jetman_walk_r1", "jetman_walk_r2", "jetman_fly_r1", "jetman_fly_r2", "platform_ledge", "platform_ground"]
    + [f"rocket_{t}_{p}" for t in ("u1", "u2", "u3", "u4") for p in ("bottom", "middle", "top")]
)


def make_normal_map(src_path: Path, dst_path: Path) -> None:
    img = Image.open(src_path).convert("RGBA")
    arr = np.asarray(img, dtype=np.float32) / 255.0
    alpha = arr[:, :, 3]
    luma = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]

    # Combine SDF thickness + surface luminance into smooth heightfield
    dist = distance_transform_edt(alpha > 0.15).astype(np.float32)
    height = np.clip(dist / 14.0, 0.0, 1.0) * 0.75 + luma * (alpha > 0.15) * 0.25
    height = gaussian_filter(height, sigma=1.2)

    gy, gx = np.gradient(height)
    strength = 3.2
    nx = -gx * strength
    ny = -gy * strength
    nz = np.ones_like(nx)
    norm = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-6

    out = np.zeros((arr.shape[0], arr.shape[1], 4), dtype=np.uint8)
    out[:, :, 0] = np.clip((nx / norm * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)
    out[:, :, 1] = np.clip((ny / norm * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)
    out[:, :, 2] = np.clip((nz / norm * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)
    out[:, :, 3] = (alpha * 255.0).astype(np.uint8)
    Image.fromarray(out, mode="RGBA").save(dst_path, "PNG")


def main() -> int:
    count = 0
    for name in TARGETS:
        src = SPRITE_DIR / f"{name}.png"
        dst = SPRITE_DIR / f"{name}_n.png"
        if src.exists():
            make_normal_map(src, dst)
            count += 1
    print(f"Generated {count} tangent-space normal maps in {SPRITE_DIR}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
