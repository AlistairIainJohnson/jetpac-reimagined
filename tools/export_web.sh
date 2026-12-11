#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

mkdir -p build/web
mkdir -p /tmp/godot_home
export HOME=/tmp/godot_home

godot --headless --path . --export-release "Web" build/web/index.html
echo "Web export written to build/web/index.html"
