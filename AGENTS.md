# AGENTS.md — Jetpac Reimagined (Godot 4.7.2)

## Stack & Engine Invariants
- **Engine**: Godot 4.7.2 Standard (`Forward+` desktop, `gl_compatibility` Web).
- **Primary Runtime Language**: Strictly typed **GDScript 2.0**.
- **Offline Tooling**: Python 3.13+ managed with `uv` in `tools/`.
- **Simulation Tick**: `physics/common/physics_ticks_per_second = 50` (20 ms fixed step matching ZX Spectrum 50 Hz `SYSVAR_FRAMES`).
- **Logical Playfield**: `256×192` (`X: 0..255` wrapping horizontally, `Y: 42..192` for Jetman, `Y >= 40` for aliens). All gameplay math runs in logical space; `game/views/` scales cleanly to `1280×720` (`canvas_items` / `expand`).
- **Simulation / Presentation Decoupling**: `core/sim/` has zero `Node2D`/rendering/audio dependencies and communicates solely via typed signals and state snapshots.

## Web Platform & WebGL 2 Invariants
- `audio/general/default_playback_type.web = 0` (Stream mode) in `project.godot`.
- Web exports wrap `web/shell.html` with a user-gesture start gate for `AudioContext`.

## Strict Godot 4 API Guardrails
- Use `Node2D`, `CharacterBody2D`, `await`, `@export`, `@onready`, `create_tween()`, `Callable`.
- Commit all `*.uid` files alongside `.gd` and `.gdshader` files.

## Verification Commands
Run the unified verification script:
```bash
./scripts/verify.sh --visual
```
Or individual tiers:
1. `godot --headless --path . --import`
2. `godot --headless --path . --check-only --script <res://path/to/script.gd>`
3. `godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit`
4. `godot --path . --resolution 1280x720 -s tools/capture_frame.gd -- res://game/jetpac_game.tscn _verify/title.png 20`
