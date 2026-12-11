#!/usr/bin/env python3
"""Decode ZX Spectrum 1-bit silhouettes from skool_blocks.json and render
genuinely modern, smooth 12x HD 2D multi-colour sprites with contour smoothing,
multi-zone shading, glowing visors/cores, and crisp outlines.
"""
import json
import sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.ndimage import distance_transform_edt

ROOT = Path(__file__).resolve().parent.parent.parent
SKOOL_JSON = ROOT / "reference" / "jetpac-sms" / "tools" / "skool_blocks.json"
OUT_DIR = ROOT / "assets" / "sprites"
MANIFEST_PATH = ROOT / "assets" / "asset_manifest.json"

SCALE = 12


def decode_skool_sprite(raw: list[int]) -> np.ndarray:
    """Decode [0, w_bytes, h_rows, ...] or [h_rows, ...] 1-bit sprite into 2D bool mask."""
    if len(raw) >= 3 and raw[0] == 0 and raw[1] in (2, 3) and 3 + raw[1] * raw[2] == len(raw):
        w_bytes, h_rows = raw[1], raw[2]
        payload = raw[3:]
    elif len(raw) >= 1 and 1 + 2 * raw[0] == len(raw):
        w_bytes, h_rows = 2, raw[0]
        payload = raw[1:]
    else:
        raise ValueError(f"Unrecognized sprite header: len={len(raw)}, head={raw[:4]}")

    mask = np.zeros((h_rows, w_bytes * 8), dtype=np.uint8)
    for r in range(h_rows):
        for b in range(w_bytes):
            byte = payload[r * w_bytes + b]
            for bit in range(8):
                if (byte >> (7 - bit)) & 1:
                    mask[r, b * 8 + bit] = 1
    return np.flipud(mask)


def smooth_silhouette(mask: np.ndarray, scale: int = SCALE, pad: int = 2) -> tuple[np.ndarray, np.ndarray]:
    """Turn stair-stepped 1-bit pixels into smooth, vector-like anti-aliased alpha."""
    padded = np.pad(mask, pad, mode="constant", constant_values=0)
    # Bilinear upscale + Gaussian contour smoothing eliminates 8-bit stair-stepping
    pil_base = Image.fromarray((padded * 255).astype(np.uint8), mode="L")
    pil_up = pil_base.resize((padded.shape[1] * scale, padded.shape[0] * scale), Image.Resampling.BICUBIC)
    blurred = pil_up.filter(ImageFilter.GaussianBlur(radius=scale * 0.42))
    smooth = np.asarray(blurred, dtype=np.float32) / 255.0
    alpha = np.clip((smooth - 0.46) * 7.5, 0.0, 1.0)
    return alpha, alpha > 0.15


def shade_multizone(
    alpha: np.ndarray,
    inside: np.ndarray,
    color_fn,
    rim_rgb: tuple[int, int, int],
    outline_rgb: tuple[int, int, int] = (18, 22, 36),
    glow_rgb: tuple[int, int, int] | None = None,
) -> Image.Image:
    """Apply smooth 3D-like bevel lighting, multi-zone colour mapping, crisp outline, and optional aura."""
    h, w = alpha.shape
    dist_in = distance_transform_edt(inside)
    dist_out = distance_transform_edt(~inside)

    gy, gx = np.gradient(dist_in)
    light = np.clip((-gx * 0.55 - gy * 0.85) * 0.42 + 0.72, 0.35, 1.28)
    bevel = np.clip(dist_in / (SCALE * 1.1), 0.0, 1.0)
    spec = (bevel ** 2.2) * np.clip(light - 0.65, 0.0, 1.0) * 1.4
    rim = np.clip(1.0 - np.abs(dist_in - 2.2) / 2.0, 0.0, 1.0) * (light > 0.75)

    yy, xx = np.mgrid[0:h, 0:w]
    ny = yy / float(max(1, h - 1))
    nx = xx / float(max(1, w - 1))

    base_rgb = color_fn(nx, ny, dist_in, h, w)  # shape (h, w, 3) float32
    out = np.zeros((h, w, 4), dtype=np.float32)

    for c in range(3):
        col = base_rgb[:, :, c] * (0.58 + 0.42 * bevel) * light + 255.0 * spec * 0.28
        col = col * (1.0 - rim * 0.45) + rim_rgb[c] * (rim * 0.45)
        # Crisp dark outline near edge (dist_in < 2.2)
        edge_t = np.clip(dist_in / 2.2, 0.0, 1.0)
        col = outline_rgb[c] * (1.0 - edge_t) + col * edge_t
        out[:, :, c] = np.clip(col, 0, 255)

    out[:, :, 3] = alpha * 255.0

    if glow_rgb is not None:
        aura = np.clip(1.0 - dist_out / (SCALE * 0.9), 0.0, 1.0) * (~inside)
        for c in range(3):
            out[:, :, c] = np.where(~inside, glow_rgb[c], out[:, :, c])
        out[:, :, 3] = np.maximum(out[:, :, 3], aura * 120.0)

    return Image.fromarray(out.astype(np.uint8), mode="RGBA")


def jetman_colors(nx: np.ndarray, ny: np.ndarray, _d: np.ndarray, _h: int, _w: int) -> np.ndarray:
    """Cassette-inspired suit: ribbed off-white suit, bronze-violet reflective visor,
    metallic grey jetpack with red stripe, cobalt-blue boots, and console laser."""
    rgb = np.zeros((*nx.shape, 3), dtype=np.float32)
    # Ribbed off-white / light-grey spacesuit
    rib = 1.0 - 0.10 * np.sin(ny * 42.0)
    rgb[:, :] = np.stack([226 * rib, 228 * rib, 236 * rib], axis=-1)
    # Dark bronze-violet reflective dome visor (upper front)
    visor = (ny >= 0.13) & (ny <= 0.32) & (nx >= 0.42) & (nx <= 0.74)
    rgb[visor] = (105, 72, 92)
    visor_spec = (ny >= 0.15) & (ny <= 0.21) & (nx >= 0.48) & (nx <= 0.64)
    rgb[visor_spec] = (235, 225, 235)
    # Metallic silver-grey jetpack with red stripe (left/back)
    pack = (ny >= 0.24) & (ny <= 0.69) & (nx <= 0.38)
    rgb[pack] = (158, 166, 182)
    pack_stripe = (ny >= 0.48) & (ny <= 0.56) & (nx <= 0.38)
    rgb[pack_stripe] = (220, 65, 55)
    # Cobalt-blue boots (matching cassette art)
    boots = ny >= 0.77
    rgb[boots] = (54, 104, 214)
    # Arm console & laser emitter
    gun = (ny >= 0.44) & (ny <= 0.57) & (nx >= 0.60)
    rgb[gun] = (185, 192, 205)
    tip = (ny >= 0.46) & (ny <= 0.54) & (nx >= 0.78)
    rgb[tip] = (245, 95, 105)
    return rgb


def rocket_colors(tier: str, part: str):
    palettes = {
        "u1": ((196, 204, 218), (225, 72, 65),  (130, 140, 158)), # Apollo: brushed steel / red / gunmetal (cassette art)
        "u2": ((220, 235, 255), (55, 130, 245), (45, 55, 75)),    # Shuttle: white/cobalt/dark
        "u3": ((245, 200, 95),  (220, 105, 40), (95, 115, 140)),  # Cargo: amber/orange/steel
        "u4": ((175, 245, 235), (155, 95, 245), (75, 220, 255)),  # Starliner: mint/violet/cyan
    }
    hull, accent, trim = palettes[tier]

    def fn(nx: np.ndarray, ny: np.ndarray, _d: np.ndarray, _h: int, _w: int) -> np.ndarray:
        rgb = np.zeros((*nx.shape, 3), dtype=np.float32)
        rgb[:, :] = hull
        if part == "top":
            rgb[ny < 0.52] = accent
            # Glowing porthole
            porthole = ((nx - 0.5) ** 2 + (ny - 0.68) ** 2) < 0.015
            rgb[porthole] = (90, 245, 255)
        elif part == "middle":
            stripe = (ny >= 0.35) & (ny <= 0.65)
            rgb[stripe] = accent
            core = ((nx - 0.5) ** 2 + (ny - 0.5) ** 2) < 0.018
            rgb[core] = trim
        else:  # bottom
            rgb[ny >= 0.65] = trim
            fins = (nx < 0.28) | (nx > 0.72)
            rgb[fins] = accent
        return rgb

    return fn


def alien_colors(species: str):
    def fn(nx: np.ndarray, ny: np.ndarray, dist: np.ndarray, _h: int, _w: int) -> np.ndarray:
        rgb = np.zeros((*nx.shape, 3), dtype=np.float32)
        core = dist > SCALE * 1.3
        if species == "meteor":
            rgb[:, :] = (235, 85, 35)
            rgb[core] = (255, 210, 80)
        elif species == "squidgy":
            rgb[:, :] = (215, 65, 235)
            rgb[core] = (95, 245, 255)
        elif species == "sphere":
            rgb[:, :] = (45, 215, 125)
            rgb[core] = (180, 255, 220)
        elif species == "jet_fighter":
            rgb[:, :] = (230, 55, 85)
            rgb[nx > 0.45] = (255, 195, 60)
            canopy = (ny >= 0.32) & (ny <= 0.58) & (nx >= 0.35) & (nx <= 0.65)
            rgb[canopy] = (90, 245, 255)
        elif species == "ufo":
            rgb[:, :] = (75, 215, 255)
            rgb[ny < 0.45] = (200, 250, 255)
            rgb[ny > 0.65] = (245, 95, 235)
        elif species == "crossed_ship":
            rgb[:, :] = (255, 175, 45)
            rgb[core] = (255, 245, 180)
            rgb[(nx < 0.25) | (nx > 0.75)] = (235, 75, 65)
        elif species == "spacecraft":
            rgb[:, :] = (115, 155, 255)
            rgb[core] = (80, 245, 255)
        elif species == "frog":
            rgb[:, :] = (95, 235, 75)
            eyes = (ny < 0.48) & (((nx - 0.35) ** 2 + (ny - 0.35) ** 2 < 0.015) | ((nx - 0.65) ** 2 + (ny - 0.35) ** 2 < 0.015))
            rgb[eyes] = (255, 240, 70)
            rgb[ny > 0.68] = (50, 175, 65)
        return rgb

    return fn


def fuel_colors(nx: np.ndarray, ny: np.ndarray, _d: np.ndarray, _h: int, _w: int) -> np.ndarray:
    rgb = np.zeros((*nx.shape, 3), dtype=np.float32)
    rgb[:, :] = (245, 75, 215)
    caps = (ny < 0.22) | (ny > 0.78)
    rgb[caps] = (255, 215, 95)
    return rgb


def treasure_colors(kind: int):
    palettes = [
        ((255, 205, 50), (255, 250, 175)),
        ((95, 245, 85), (235, 255, 110)),
        ((70, 230, 255), (255, 120, 245)),
        ((245, 95, 245), (120, 255, 255)),
        ((155, 245, 255), (255, 255, 255)),
    ]
    c0, c1 = palettes[kind % 5]

    def fn(nx: np.ndarray, ny: np.ndarray, dist: np.ndarray, _h: int, _w: int) -> np.ndarray:
        rgb = np.zeros((*nx.shape, 3), dtype=np.float32)
        rgb[:, :] = c0
        rgb[dist > SCALE * 0.9] = c1
        return rgb

    return fn


def build_platform_sprite(width_px: int, is_ground: bool) -> Image.Image:
    w = width_px * 2 * SCALE
    h = 8 * SCALE
    arr = np.zeros((h, w, 4), dtype=np.uint8)
    top_col = (255, 220, 95) if is_ground else (110, 250, 175)
    body_col = (135, 100, 42) if is_ground else (38, 125, 88)
    dark_col = (48, 34, 14) if is_ground else (16, 48, 38)

    for y in range(h):
        t = y / float(h - 1)
        if y < 8:
            c = top_col
        elif y < 18:
            c = body_col
        else:
            c = (
                int(body_col[0] * (1 - t) + dark_col[0] * t),
                int(body_col[1] * (1 - t) + dark_col[1] * t),
                int(body_col[2] * (1 - t) + dark_col[2] * t),
            )
        arr[y, :, :3] = c
        arr[y, :, 3] = 255 if y < h - 8 else int(255 * (1.0 - (y - (h - 8)) / 8.0))

    for rx in range(20, w - 20, 48):
        arr[20:28, rx:rx + 8, :3] = top_col
    return Image.fromarray(arr, mode="RGBA")


def build_powerup_sprite(kind: str) -> Image.Image:
    sz = 16 * SCALE
    arr = np.zeros((sz, sz, 4), dtype=np.uint8)
    yy, xx = np.mgrid[0:sz, 0:sz]
    cx, cy = sz / 2.0, sz / 2.0
    r = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
    rad = sz * 0.38
    ring = (r >= rad - 8) & (r <= rad)
    core = r < rad - 8
    halo = np.clip(1.0 - np.maximum(0.0, r - rad) / 16.0, 0.0, 1.0)
    c_ring = (255, 225, 85) if kind == "overcharge" else (85, 235, 255)
    c_core = (255, 85, 35) if kind == "overcharge" else (45, 115, 255)
    for c in range(3):
        arr[:, :, c] = np.where(core, c_core[c], c_ring[c])
    arr[:, :, 3] = np.where(core | ring, 255, (halo * 140).astype(np.uint8))
    return Image.fromarray(arr, mode="RGBA")


def main() -> int:
    blocks = json.loads(SKOOL_JSON.read_text(encoding="utf-8"))
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    manifest: dict[str, dict] = {}

    def save_sprite(name: str, img: Image.Image, logical_w: int, logical_h: int) -> None:
        path = OUT_DIR / f"{name}.png"
        img.save(path, "PNG")
        manifest[name] = {
            "path": f"res://assets/sprites/{name}.png",
            "width": img.width,
            "height": img.height,
            "logical_w": logical_w,
            "logical_h": logical_h,
        }

    # 1. Jetman
    for out_name, sk_key in [
        ("jetman_walk_r1", "gfx_jetman_walk_right1"),
        ("jetman_walk_r2", "gfx_jetman_walk_right2"),
        ("jetman_fly_r1", "gfx_jetman_fly_right1"),
        ("jetman_fly_r2", "gfx_jetman_fly_right2"),
    ]:
        mask = decode_skool_sprite(blocks[sk_key]["bytes"])
        alpha, inside = smooth_silhouette(mask)
        img = shade_multizone(alpha, inside, jetman_colors, (120, 225, 255), (15, 20, 35), (70, 175, 255))
        save_sprite(out_name, img, mask.shape[1], mask.shape[0])

    # 2. Rockets U1..U4
    for tier_name, sk_tier, rim_c in [
        ("u1", "u1", (255, 130, 100)),
        ("u2", "u3", (110, 210, 255)),
        ("u3", "u4", (255, 190, 80)),
        ("u4", "u5", (185, 140, 255)),
    ]:
        for part in ("bottom", "middle", "top"):
            mask = decode_skool_sprite(blocks[f"gfx_rocket_{sk_tier}_{part}"]["bytes"])
            alpha, inside = smooth_silhouette(mask)
            img = shade_multizone(alpha, inside, rocket_colors(tier_name, part), rim_c)
            save_sprite(f"rocket_{tier_name}_{part}", img, mask.shape[1], mask.shape[0])

    # 3. Eight Alien Species
    for out_name, sp_id, sk_key, rim_c, glow_c in [
        ("alien_meteor",       "meteor",       "gfx_meteor1",        (255, 180, 90),  (255, 100, 35)),
        ("alien_squidgy",      "squidgy",      "gfx_squidgy_alien1", (130, 255, 255), (210, 60, 230)),
        ("alien_sphere",       "sphere",       "gfx_sphere_alien1",  (170, 255, 220), (50, 220, 120)),
        ("alien_jet_fighter",  "jet_fighter",  "gfx_jet_fighter",    (255, 220, 110), (255, 65, 85)),
        ("alien_ufo",          "ufo",          "gfx_ufo",            (255, 140, 255), (70, 210, 255)),
        ("alien_crossed_ship", "crossed_ship", "gfx_cross_ship",     (255, 240, 160), (255, 170, 45)),
        ("alien_spacecraft",   "spacecraft",   "gfx_space_craft",    (110, 245, 255), (110, 145, 255)),
        ("alien_frog",         "frog",         "gfx_frog_alien",     (255, 245, 90),  (95, 230, 65)),
    ]:
        mask = decode_skool_sprite(blocks[sk_key]["bytes"])
        alpha, inside = smooth_silhouette(mask)
        img = shade_multizone(alpha, inside, alien_colors(sp_id), rim_c, (15, 18, 30), glow_c)
        save_sprite(out_name, img, mask.shape[1], mask.shape[0])

    # 4. Fuel pod & treasures
    fmask = decode_skool_sprite(blocks["gfx_fuel_pod"]["bytes"])
    falpha, finside = smooth_silhouette(fmask)
    save_sprite("fuel_pod", shade_multizone(falpha, finside, fuel_colors, (255, 255, 140), (25, 10, 28), (240, 65, 210)), fmask.shape[1], fmask.shape[0])

    for i, sk_key in enumerate(["gfx_gold_bar", "gfx_radiation", "gfx_chemical_weapon", "gfx_plutonium", "gfx_diamond"]):
        tmask = decode_skool_sprite(blocks[sk_key]["bytes"])
        ta, ti = smooth_silhouette(tmask)
        save_sprite(f"treasure_{i}", shade_multizone(ta, ti, treasure_colors(i), (255, 255, 255), (18, 20, 32), (200, 240, 255)), tmask.shape[1], tmask.shape[0])

    # 5. Platforms & Power-Ups
    save_sprite("platform_ledge", build_platform_sprite(35, False), 70, 8)
    save_sprite("platform_ground", build_platform_sprite(136, True), 272, 8)
    save_sprite("powerup_overcharge", build_powerup_sprite("overcharge"), 16, 16)
    save_sprite("powerup_emp", build_powerup_sprite("emp"), 16, 16)

    MANIFEST_PATH.write_text(json.dumps({"scale": SCALE, "sprites": manifest}, indent=2), encoding="utf-8")
    print(f"Generated {len(manifest)} 12x smooth multi-colour HD sprites into {OUT_DIR}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
