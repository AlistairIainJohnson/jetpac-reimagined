# Jetpac Reimagined (Godot 4.7.2)

A modern, non-commercial personal homage to Ultimate Play the Game's 1983 ZX Spectrum classic ***Jetpac***, built in **Godot 4.7.2 Standard** (`Forward+` desktop, `gl_compatibility` Web).

Preserves 50 Hz Z80 simulation parity (`256×192` logical playfield, subpixel physics interpolation, velocity-capped thrust, capsule-vs-circle alien collision, quad-laser breakup, U1–U4 16-level rocket cycle, 8 alien waves, and 1P/2P turn swapping) while adding pre-rendered Blender 3D-to-2D HD sprites with 2D normal maps, real-time `PointLight2D` rim-lighting, and a 32-bar A–B–A'–C 4-stem adaptive synthwave soundtrack.

---

## Features & Modes

- **Classic 1983 Mode**: Authentic 50 Hz physics, 1P or alternating 2P (with P1 `5/4` bonus-life quirk), and canonical `$70C2` per-species scoring.
- **Refuelled Enhanced Mode** *(default)*:
  - **U1–U4 Tier Checkpoints**, **Mixed Waves**, and **Anti-Camp AI** on higher loops.
  - **Single-Slot Falling Power-Ups**: **Laser Overcharge** and **Pocket EMP** (`E`).
  - **Combo Multipliers** (`1x → 4x`), **Holographic Fuel Drop-Beacon**, **+500 Mid-Air Catch**, **Early Fast-Drop** (`S` / `Down`), and **10,000-pt Bonus Life**.
  - **End-of-Tier Meteor Storm** (Levels 4, 8, 12, 16) and **Crash-Landing Rocket Breakup** (spinning parabolic scatter onto platforms).
  - **Simultaneous 2P Co-Op**: P1 (`WASD + Space`) and P2 (`Arrows + Enter/Shift`) with competitive item drops.
  - **Challenge Mutators**: `Zero-G Drift`, `One-Hit Fuel`, `Time Attack`, and `Boss Rush`.
- **Visual & Audio Polish**:
  - **Diegetic On-Rocket Fuel Bar**, **All-Platform Thruster Dust**, **Micro-Hitstop & Camera Shake**, and optional **CRT Scanlines**.
  - **32-Bar A–B–A'–C Adaptive Synthwave** (per-tier key/tempo shifts + takeoff/landing musical stingers), **Spatial Stereo SFX**, and optional **Jetpack Hum**.
- **Testing & Web Export**:
  - **Settings / Pause** includes `Infinite Lives (Test)`, `Test Level Warp (1–16)`, and optional `Mouse Aim (LMB)`.
  - Automated verification (`15` GUT simulation tests + `4` Python pipeline tests) and single-threaded WebGL2 export ([`deploy_web.yml`](.github/workflows/deploy_web.yml)) with click-to-start `AudioContext` gate ([`web/shell.html`](web/shell.html)).

## Controls

| Action | 1P / 2P Alternating | 2P Co-Op |
|---|---|---|
| Move | `A/D` or `Left/Right` | P1: `A/D` · P2: `Left/Right` |
| Thrust | `W` or `Up` | P1: `W` · P2: `Up` |
| Fire | `Space` / `Enter` *(or `LMB` in Mouse Aim)* | P1: `Space` · P2: `Enter`/`Shift` |
| Early Drop | `S` / `Down` | P1: `S` · P2: `Down` |
| Pocket EMP | `E` | `E` |
| Pause / Settings / Level Warp | `Esc` / `P` | `Esc` / `P` |
| Mute Audio | `M` | `M` |

## Verification & Tooling

```bash
./scripts/verify.sh
```

Offline regeneration (when modifying sprites or audio):
```bash
blender --background --python tools/asset_pipeline/render_3d_sprites.py
uv run --directory tools python asset_pipeline/build_normal_maps.py
uv run --directory tools python audio_pipeline/render_audio.py
```

## Attributions & Personal Homage Notice

***Jetpac* (1983)** is © 1983 Tim & Chris Stamper / Ultimate Play the Game (rights held by Microsoft / Rare Ltd). This project is a non-commercial, personal educational homage. Full machine-readable credits are recorded in [`attributions.json`](attributions.json).
