#!/usr/bin/env python3
"""Headless Blender 5.3.0 3D-to-2D HD Sprite Renderer for Jetpac Reimagined.

Models and renders Jetman (cassette-cover inspired), U1-U4 rockets, all 8 alien
species, fuel pods, treasures, power-ups, and metallic lunar platforms using
orthographic studio + rim lighting to transparent HD PNGs in assets/sprites/.

Usage:
    blender --background --python tools/asset_pipeline/render_3d_sprites.py
"""
import json
import math
from pathlib import Path
import bpy

ROOT = Path(__file__).resolve().parent.parent.parent
OUT_DIR = ROOT / "assets" / "sprites"
MANIFEST_PATH = ROOT / "assets" / "asset_manifest.json"
SCALE = 12


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def setup_render(res_x: int, res_y: int, ortho_scale: float) -> bpy.types.Object:
    scene = bpy.context.scene
    # Use EEVEE for fast, crisp studio-lit 3D-to-2D sprite rendering
    for engine in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
        try:
            scene.render.engine = engine
            break
        except Exception:
            continue

    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"

    # 3-point studio lighting (key, cool fill, strong rim)
    def add_light(name: str, ltype: str, loc: tuple, rot: tuple, energy: float, color=(1, 1, 1)):
        ldata = bpy.data.lights.new(name=name, type=ltype)
        ldata.energy = energy
        ldata.color = color
        lobj = bpy.data.objects.new(name=name, object_data=ldata)
        lobj.location = loc
        lobj.rotation_euler = rot
        scene.collection.objects.link(lobj)

    add_light("KeyLight", "SUN", (4, -6, 6), (math.radians(52), math.radians(-20), math.radians(28)), 4.0, (1.0, 0.98, 0.95))
    add_light("FillLight", "SUN", (-5, -5, 2), (math.radians(70), math.radians(25), math.radians(-35)), 1.6, (0.65, 0.80, 1.0))
    add_light("RimLight", "SUN", (0, 6, 4), (math.radians(120), 0, 0), 3.2, (0.85, 0.95, 1.0))

    cam_data = bpy.data.cameras.new("OrthoCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = ortho_scale
    cam_obj = bpy.data.objects.new("OrthoCam", cam_data)
    cam_obj.location = (0.0, -8.0, 0.0)
    cam_obj.rotation_euler = (math.radians(90), 0.0, 0.0)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj
    return cam_obj


def make_mat(name: str, color: tuple, metallic: float = 0.2, roughness: float = 0.35, emission: tuple | None = None, emission_strength: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def add_part(kind: str, loc=(0, 0, 0), scale=(1, 1, 1), rot=(0, 0, 0), mat=None, bevel: float = 0.0, segs: int = 28, subsurf: int = 0) -> bpy.types.Object:
    if kind == "sphere":
        bpy.ops.mesh.primitive_uv_sphere_add(segments=segs, ring_count=18, location=loc)
    elif kind == "cylinder":
        bpy.ops.mesh.primitive_cylinder_add(vertices=segs, location=loc)
    elif kind == "cone":
        bpy.ops.mesh.primitive_cone_add(vertices=segs, location=loc)
    elif kind == "torus":
        bpy.ops.mesh.primitive_torus_add(major_segments=segs, minor_segments=14, location=loc)
    else:
        bpy.ops.mesh.primitive_cube_add(location=loc)

    obj = bpy.context.active_object
    obj.scale = scale
    obj.rotation_euler = tuple(math.radians(a) for a in rot)
    bpy.ops.object.shade_smooth()
    if bevel > 0.0:
        mod = obj.modifiers.new(name="Bevel", type="BEVEL")
        mod.width = bevel
        mod.segments = 3
    if subsurf > 0:
        smod = obj.modifiers.new(name="Subsurf", type="SUBSURF")
        smod.levels = subsurf
        smod.render_levels = subsurf
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def add_capsule(p0: tuple, p1: tuple, radius: float, mat) -> None:
    """Smooth rounded limb segment between two 3D points with spherical joints."""
    dx, dy, dz = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
    length = math.sqrt(dx * dx + dy * dy + dz * dz)
    mid = ((p0[0] + p1[0]) * 0.5, (p0[1] + p1[1]) * 0.5, (p0[2] + p1[2]) * 0.5)
    # Orient cylinder Z-axis along (dx, dy, dz)
    pitch = math.degrees(math.acos(max(-1.0, min(1.0, dz / max(1e-5, length)))))
    yaw = math.degrees(math.atan2(dy, dx))
    add_part("cylinder", mid, (radius, radius, length * 0.5), (0, pitch, yaw), mat=mat)
    add_part("sphere", p0, (radius, radius, radius), mat=mat)
    add_part("sphere", p1, (radius, radius, radius), mat=mat)


def build_jetman(pose: str) -> None:
    """Build sleek, rounded, articulated spaceman with twin-tank jetpack (facing +X)."""
    m_suit = make_mat("Suit", (0.90, 0.91, 0.95), metallic=0.05, roughness=0.40)
    m_rib = make_mat("SuitRib", (0.74, 0.77, 0.84), metallic=0.12, roughness=0.45)
    m_visor = make_mat("Visor", (0.24, 0.14, 0.24), metallic=0.72, roughness=0.06)
    m_pack = make_mat("Jetpack", (0.68, 0.72, 0.78), metallic=0.78, roughness=0.22)
    m_red = make_mat("RedTrim", (0.90, 0.16, 0.14), metallic=0.25, roughness=0.28)
    m_boot = make_mat("Boot", (0.16, 0.38, 0.86), metallic=0.15, roughness=0.32)
    m_gun = make_mat("Gun", (0.42, 0.46, 0.54), metallic=0.82, roughness=0.22)
    m_emit = make_mat("Emitter", (1.0, 0.25, 0.45), metallic=0.0, roughness=0.2, emission=(1.0, 0.25, 0.45), emission_strength=3.2)

    # Smooth space helmet + wrap-around tinted visor + ear comms pod + air hose
    add_part("sphere", (0.06, 0.0, 0.66), (0.33, 0.32, 0.33), mat=m_suit)
    add_part("sphere", (0.19, -0.02, 0.66), (0.25, 0.26, 0.23), mat=m_visor)
    add_part("cylinder", (0.00, -0.30, 0.66), (0.08, 0.08, 0.05), (90, 0, 0), mat=m_rib)
    add_part("torus", (0.05, 0.0, 0.39), (0.23, 0.22, 0.14), mat=m_rib)
    # Curved breathing hose from helmet back to jetpack
    add_capsule((-0.14, -0.14, 0.56), (-0.28, -0.12, 0.34), 0.045, m_rib)

    # Rounded spacesuit torso & padded suit rings
    add_part("sphere", (0.04, 0.0, 0.14), (0.27, 0.24, 0.34), mat=m_suit)
    for rz in (-0.06, 0.08, 0.22):
        add_part("torus", (0.04, 0.0, rz), (0.25, 0.22, 0.12), mat=m_rib)

    # Sleek twin-tank jetpack (two rounded tanks + upper cowling + red band + flared nozzles)
    for ty in (-0.11, 0.11):
        add_capsule((-0.31, ty, 0.30), (-0.31, ty, -0.12), 0.12, m_pack)
        add_part("torus", (-0.31, ty, 0.02), (0.125, 0.125, 0.10), mat=m_red)
        add_part("cone", (-0.31, ty, -0.27), (0.09, 0.09, 0.13), mat=m_gun)
    # Jetpack harness straps across chest
    add_capsule((-0.20, -0.16, 0.26), (0.14, -0.18, 0.22), 0.045, m_red)

    # Articulated arm & gloved hand holding laser blaster
    add_capsule((0.12, -0.22, 0.26), (0.28, -0.22, 0.12), 0.075, m_suit)
    add_capsule((0.28, -0.22, 0.12), (0.46, -0.18, 0.14), 0.070, m_suit)
    add_part("sphere", (0.48, -0.18, 0.14), (0.085, 0.075, 0.075), mat=m_boot)  # Blue space glove
    add_capsule((0.48, -0.16, 0.15), (0.68, -0.16, 0.15), 0.048, m_gun)         # Blaster barrel
    add_part("sphere", (0.71, -0.16, 0.15), (0.055, 0.055, 0.055), mat=m_emit)

    # Articulated legs (thigh -> knee -> shin) & rounded cobalt-blue space boots
    if pose == "walk1":
        # Front leg forward, back leg trailing
        add_capsule((0.06, -0.10, -0.12), (0.18, -0.10, -0.38), 0.095, m_suit)
        add_capsule((0.18, -0.10, -0.38), (0.24, -0.10, -0.64), 0.088, m_suit)
        add_capsule((0.22, -0.10, -0.68), (0.36, -0.10, -0.68), 0.095, m_boot)
        add_capsule((0.00, 0.10, -0.12), (-0.08, 0.10, -0.38), 0.095, m_suit)
        add_capsule((-0.08, 0.10, -0.38), (-0.12, 0.10, -0.64), 0.088, m_suit)
        add_capsule((-0.14, 0.10, -0.68), (0.00, 0.10, -0.68), 0.095, m_boot)
    elif pose == "walk2":
        # Passing stride (legs together vertically) so walk1 (/\) <-> walk2 (||) visibly animates
        add_capsule((0.04, -0.10, -0.12), (0.04, -0.10, -0.38), 0.095, m_suit)
        add_capsule((0.04, -0.10, -0.38), (0.04, -0.10, -0.64), 0.088, m_suit)
        add_capsule((0.02, -0.10, -0.68), (0.16, -0.10, -0.68), 0.095, m_boot)
        add_capsule((0.02, 0.10, -0.12), (0.06, 0.10, -0.36), 0.095, m_suit)
        add_capsule((0.06, 0.10, -0.36), (0.02, 0.10, -0.60), 0.088, m_suit)
        add_capsule((0.00, 0.10, -0.64), (0.14, 0.10, -0.64), 0.095, m_boot)
    else:  # fly1 / fly2 (bent-knee tucked rocket-pack pose from cassette cover)
        tuck = 0.04 if pose == "fly2" else 0.0
        add_capsule((0.06, -0.10, -0.12), (0.22, -0.10, -0.30 + tuck), 0.095, m_suit)
        add_capsule((0.22, -0.10, -0.30 + tuck), (0.12, -0.10, -0.54 + tuck), 0.088, m_suit)
        add_capsule((0.10, -0.10, -0.58 + tuck), (0.26, -0.10, -0.58 + tuck), 0.095, m_boot)
        add_capsule((0.00, 0.10, -0.12), (0.12, 0.10, -0.34 - tuck), 0.095, m_suit)
        add_capsule((0.12, 0.10, -0.34 - tuck), (0.00, 0.10, -0.58 - tuck), 0.088, m_suit)
        add_capsule((-0.02, 0.10, -0.62 - tuck), (0.14, 0.10, -0.62 - tuck), 0.095, m_boot)


def build_rocket_part(tier: str, part: str) -> None:
    palettes = {
        "u1": ((0.78, 0.81, 0.86), (0.85, 0.18, 0.16), (0.35, 0.40, 0.48), (0.25, 0.90, 1.0)),
        "u2": ((0.90, 0.93, 0.98), (0.18, 0.45, 0.92), (0.18, 0.20, 0.25), (0.35, 0.95, 1.0)),
        "u3": ((0.92, 0.72, 0.25), (0.85, 0.35, 0.12), (0.32, 0.36, 0.42), (0.30, 1.0, 0.55)),
        "u4": ((0.72, 0.92, 0.90), (0.58, 0.28, 0.92), (0.35, 0.42, 0.55), (0.30, 0.95, 1.0)),
    }
    c_hull, c_acc, c_dark, c_glow = palettes[tier]
    m_hull = make_mat("Hull", c_hull, metallic=0.65, roughness=0.25)
    m_acc = make_mat("Accent", c_acc, metallic=0.4, roughness=0.3)
    m_dark = make_mat("Dark", c_dark, metallic=0.75, roughness=0.35)
    m_glow = make_mat("Glow", c_glow, metallic=0.0, roughness=0.1, emission=c_glow, emission_strength=2.5)

    if part == "top":
        # Bottom collar starts flush at Z = -0.90 so it locks onto middle module
        add_part("cylinder", (0, 0, -0.65), (0.40, 0.40, 0.25), mat=m_hull)
        add_part("cone", (0, 0, 0.12), (0.40, 0.40, 0.54), mat=m_acc)
        # Twin spires like cassette art for U1
        if tier == "u1":
            add_part("cylinder", (-0.17, 0, 0.48), (0.045, 0.045, 0.30), mat=m_dark)
            add_part("cylinder", (0.17, 0, 0.48), (0.045, 0.045, 0.30), mat=m_dark)
        add_part("sphere", (0, -0.34, -0.58), (0.13, 0.08, 0.13), mat=m_glow)
    elif part == "middle":
        # Full-height cylinder Z = -0.90 .. +0.90 so bottom & top lock seamlessly
        add_part("cylinder", (0, 0, 0.0), (0.40, 0.40, 0.90), mat=m_hull)
        add_part("torus", (0, 0, 0.45), (0.41, 0.41, 0.12), mat=m_acc)
        add_part("torus", (0, 0, -0.45), (0.41, 0.41, 0.12), mat=m_dark)
        add_part("sphere", (0, -0.36, 0.0), (0.14, 0.08, 0.14), mat=m_glow)
    else:  # bottom
        # Thruster bells rest at Z = -0.90; upper hull reaches flush to Z = +0.90
        add_part("cylinder", (0, 0, 0.18), (0.42, 0.42, 0.72), mat=m_hull)
        add_part("cone", (-0.43, 0, -0.25), (0.18, 0.08, 0.48), (0, -16, 0), mat=m_acc)
        add_part("cone", (0.43, 0, -0.25), (0.18, 0.08, 0.48), (0, 16, 0), mat=m_acc)
        add_part("cone", (-0.20, 0, -0.72), (0.14, 0.14, 0.18), mat=m_dark)
        add_part("cone", (0.20, 0, -0.72), (0.14, 0.14, 0.18), mat=m_dark)


def build_alien(species: str) -> None:
    if species == "meteor":
        m_rock = make_mat("Rock", (0.85, 0.28, 0.12), metallic=0.15, roughness=0.7)
        m_lava = make_mat("Lava", (1.0, 0.65, 0.15), emission=(1.0, 0.55, 0.1), emission_strength=3.0)
        add_part("sphere", (0, 0, 0), (0.55, 0.50, 0.48), mat=m_rock, segs=10)
        add_part("sphere", (0.12, -0.25, 0.10), (0.28, 0.28, 0.28), mat=m_lava, segs=8)
    elif species == "squidgy":
        m_body = make_mat("Squid", (0.85, 0.20, 0.88), metallic=0.1, roughness=0.25)
        m_eye = make_mat("Eye", (0.3, 1.0, 1.0), emission=(0.3, 1.0, 1.0), emission_strength=2.8)
        add_part("sphere", (0, 0, 0.15), (0.52, 0.45, 0.45), mat=m_body)
        for tx in (-0.32, 0.0, 0.32):
            add_part("cone", (tx, 0, -0.35), (0.12, 0.12, 0.30), (180, 0, 0), mat=m_body)
        add_part("sphere", (-0.18, -0.38, 0.22), (0.11, 0.08, 0.11), mat=m_eye)
        add_part("sphere", (0.18, -0.38, 0.22), (0.11, 0.08, 0.11), mat=m_eye)
    elif species == "sphere":
        m_orb = make_mat("Orb", (0.18, 0.85, 0.45), metallic=0.6, roughness=0.2)
        m_ring = make_mat("Ring", (0.35, 1.0, 0.85), emission=(0.35, 1.0, 0.85), emission_strength=2.5)
        add_part("sphere", (0, 0, 0), (0.50, 0.50, 0.50), mat=m_orb)
        add_part("torus", (0, 0, 0), (0.62, 0.62, 0.25), (25, 15, 0), mat=m_ring)
    elif species == "jet_fighter":
        m_red = make_mat("Fighter", (0.90, 0.15, 0.25), metallic=0.65, roughness=0.22)
        m_gold = make_mat("Gold", (0.98, 0.78, 0.22), metallic=0.8, roughness=0.2)
        m_canopy = make_mat("Canopy", (0.3, 0.95, 1.0), emission=(0.3, 0.95, 1.0), emission_strength=2.0)
        add_part("cone", (0.10, 0, 0), (0.24, 0.24, 0.72), (0, 90, 0), mat=m_red)
        add_part("cube", (-0.15, 0, 0), (0.32, 0.55, 0.05), mat=m_gold, bevel=0.02)
        add_part("sphere", (0.15, -0.10, 0.12), (0.22, 0.14, 0.12), mat=m_canopy)
    elif species == "ufo":
        m_chrome = make_mat("Chrome", (0.55, 0.85, 0.98), metallic=0.85, roughness=0.15)
        m_dome = make_mat("Dome", (0.75, 0.95, 1.0), metallic=0.3, roughness=0.1, emission=(0.3, 0.85, 1.0), emission_strength=1.5)
        m_rim = make_mat("Rim", (0.95, 0.30, 0.95), emission=(0.95, 0.30, 0.95), emission_strength=2.5)
        add_part("sphere", (0, 0, -0.05), (0.68, 0.68, 0.22), mat=m_chrome)
        add_part("sphere", (0, 0, 0.15), (0.35, 0.35, 0.24), mat=m_dome)
        add_part("torus", (0, 0, -0.05), (0.65, 0.65, 0.12), mat=m_rim)
    elif species == "crossed_ship":
        m_gold = make_mat("GoldShip", (0.98, 0.65, 0.15), metallic=0.7, roughness=0.25)
        m_fin = make_mat("Fin", (0.90, 0.22, 0.20), metallic=0.5, roughness=0.3)
        m_core = make_mat("Core", (1.0, 0.95, 0.7), emission=(1.0, 0.95, 0.7), emission_strength=3.0)
        add_part("cube", (0, 0, 0), (0.65, 0.16, 0.14), (0, 45, 0), mat=m_gold, bevel=0.03)
        add_part("cube", (0, 0, 0), (0.65, 0.16, 0.14), (0, -45, 0), mat=m_fin, bevel=0.03)
        add_part("sphere", (0, -0.15, 0), (0.20, 0.20, 0.20), mat=m_core)
    elif species == "spacecraft":
        m_blue = make_mat("BlueShip", (0.25, 0.45, 0.95), metallic=0.7, roughness=0.22)
        m_glow = make_mat("Thrust", (0.35, 0.95, 1.0), emission=(0.35, 0.95, 1.0), emission_strength=2.8)
        add_part("cone", (0.05, 0, 0), (0.32, 0.28, 0.68), (0, 90, 0), mat=m_blue)
        add_part("cube", (-0.10, 0, 0.26), (0.28, 0.12, 0.16), mat=m_blue, bevel=0.02)
        add_part("cube", (-0.10, 0, -0.26), (0.28, 0.12, 0.16), mat=m_blue, bevel=0.02)
        add_part("sphere", (-0.48, 0, 0), (0.14, 0.14, 0.14), mat=m_glow)
    else:  # frog
        m_frog = make_mat("Frog", (0.35, 0.88, 0.25), metallic=0.1, roughness=0.35)
        m_eye = make_mat("FrogEye", (1.0, 0.92, 0.20), emission=(1.0, 0.90, 0.15), emission_strength=2.0)
        add_part("sphere", (0, 0, -0.08), (0.55, 0.42, 0.40), mat=m_frog)
        add_part("sphere", (-0.24, -0.25, 0.26), (0.16, 0.16, 0.16), mat=m_eye)
        add_part("sphere", (0.24, -0.25, 0.26), (0.16, 0.16, 0.16), mat=m_eye)
        add_part("cube", (-0.36, 0, -0.34), (0.16, 0.16, 0.10), mat=m_frog, bevel=0.04)
        add_part("cube", (0.36, 0, -0.34), (0.16, 0.16, 0.10), mat=m_frog, bevel=0.04)


def build_item(name: str) -> None:
    if name == "fuel_pod":
        m_mag = make_mat("Fuel", (0.92, 0.22, 0.82), metallic=0.45, roughness=0.25, emission=(0.8, 0.15, 0.7), emission_strength=0.6)
        m_gold = make_mat("Cap", (0.98, 0.80, 0.25), metallic=0.85, roughness=0.2)
        # Bottom cap rests flush at Z = -0.88
        add_part("cylinder", (0, 0, -0.26), (0.50, 0.42, 0.54), mat=m_mag)
        add_part("cylinder", (0, 0, 0.30), (0.54, 0.46, 0.08), mat=m_gold)
        add_part("cylinder", (0, 0, -0.80), (0.54, 0.46, 0.08), mat=m_gold)
    elif name.startswith("treasure_"):
        idx = int(name.split("_")[1])
        cols = [(1.0, 0.82, 0.18), (0.35, 0.95, 0.30), (0.25, 0.90, 1.0), (0.95, 0.35, 0.95), (0.65, 0.98, 1.0)]
        m = make_mat("Treasure", cols[idx], metallic=0.8, roughness=0.15, emission=cols[idx], emission_strength=1.2)
        if idx == 0:
            add_part("cube", (0, 0, -0.56), (0.58, 0.32, 0.28), (6, 12, 0), mat=m, bevel=0.05)
        elif idx == 4:
            add_part("sphere", (0, 0, -0.32), (0.48, 0.48, 0.56), mat=m, segs=6)
        else:
            add_part("cylinder", (0, 0, -0.40), (0.42, 0.42, 0.48), (10, 8, 0), mat=m)
    elif name == "powerup_overcharge":
        m_core = make_mat("Over", (1.0, 0.35, 0.12), emission=(1.0, 0.35, 0.12), emission_strength=3.0)
        m_ring = make_mat("Ring", (1.0, 0.88, 0.30), metallic=0.8, roughness=0.15)
        add_part("sphere", (0, 0, -0.26), (0.35, 0.35, 0.35), mat=m_core)
        add_part("torus", (0, 0, -0.26), (0.58, 0.58, 0.22), (35, 25, 0), mat=m_ring)
    elif name == "powerup_emp":
        m_core = make_mat("EMP", (0.20, 0.65, 1.0), emission=(0.20, 0.65, 1.0), emission_strength=3.0)
        m_ring = make_mat("Ring", (0.65, 0.95, 1.0), metallic=0.8, roughness=0.15)
        add_part("sphere", (0, 0, -0.26), (0.35, 0.35, 0.35), mat=m_core)
        add_part("torus", (0, 0, -0.26), (0.58, 0.58, 0.22), (-35, 25, 0), mat=m_ring)


def build_platform(is_ground: bool) -> None:
    if is_ground:
        m_top = make_mat("Top", (0.95, 0.78, 0.28), metallic=0.7, roughness=0.25)
        m_body = make_mat("Body", (0.42, 0.32, 0.16), metallic=0.65, roughness=0.4)
        w = 13.6
    else:
        m_top = make_mat("Top", (0.35, 0.95, 0.62), metallic=0.4, roughness=0.2, emission=(0.2, 0.85, 0.5), emission_strength=0.9)
        m_body = make_mat("Body", (0.14, 0.36, 0.28), metallic=0.7, roughness=0.35)
        w = 3.5
    # Align top surface flush to top of sprite (Z = +0.39) so items sit directly on platform top
    add_part("cube", (0, 0, 0.31), (w, 0.6, 0.08), mat=m_top, bevel=0.02)
    add_part("cube", (0, 0, 0.05), (w * 0.98, 0.5, 0.22), mat=m_body, bevel=0.03)


def render_asset(name: str, res_x: int, res_y: int, ortho: float, builder_fn) -> dict:
    clear_scene()
    setup_render(res_x, res_y, ortho)
    builder_fn()
    out_path = OUT_DIR / f"{name}.png"
    bpy.context.scene.render.filepath = str(out_path)
    bpy.ops.render.render(write_still=True)
    return {
        "path": f"res://assets/sprites/{name}.png",
        "width": res_x,
        "height": res_y,
    }


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    manifest = {}

    # Jetman (192x288 = 16x24 * 12)
    for out_name, pose in [("jetman_walk_r1", "walk1"), ("jetman_walk_r2", "walk2"), ("jetman_fly_r1", "fly1"), ("jetman_fly_r2", "fly2")]:
        manifest[out_name] = render_asset(out_name, 16 * SCALE, 24 * SCALE, 2.2, lambda p=pose: build_jetman(p))

    # Rockets U1-U4 (192x192 = 16x16 * 12)
    for tier in ("u1", "u2", "u3", "u4"):
        for part in ("bottom", "middle", "top"):
            name = f"rocket_{tier}_{part}"
            manifest[name] = render_asset(name, 16 * SCALE, 16 * SCALE, 1.8, lambda t=tier, pt=part: build_rocket_part(t, pt))

    # Eight Alien Species (192x192)
    for sp in ("meteor", "squidgy", "sphere", "jet_fighter", "ufo", "crossed_ship", "spacecraft", "frog"):
        name = f"alien_{sp}"
        manifest[name] = render_asset(name, 16 * SCALE, 16 * SCALE, 1.8, lambda s=sp: build_alien(s))

    # Fuel pod, treasures, power-ups (192x192)
    for item_name in ["fuel_pod", "powerup_overcharge", "powerup_emp"] + [f"treasure_{i}" for i in range(5)]:
        manifest[item_name] = render_asset(item_name, 16 * SCALE, 16 * SCALE, 1.8, lambda n=item_name: build_item(n))

    # Platforms
    manifest["platform_ledge"] = render_asset("platform_ledge", 70 * SCALE, 8 * SCALE, 7.2, lambda: build_platform(False))
    manifest["platform_ground"] = render_asset("platform_ground", 272 * SCALE, 8 * SCALE, 27.5, lambda: build_platform(True))

    MANIFEST_PATH.write_text(json.dumps({"scale": SCALE, "sprites": manifest}, indent=2), encoding="utf-8")
    print(f"Rendered {len(manifest)} 3D-to-2D HD sprites via Blender into {OUT_DIR}")


if __name__ == "__main__":
    main()
