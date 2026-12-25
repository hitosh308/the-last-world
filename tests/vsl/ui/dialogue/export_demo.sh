#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd)"
godot="${GODOT_BIN:-godot}"
mkdir -p -- "$root/build"
touch -- "$root/build/.gdignore"
stage="$(mktemp -d "$root/build/dialogue-web-project.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
output="$root/build/dialogue-web"
mkdir -p -- "$output"
cp -a -- "$root"/{assets,data,scenes,src,tests,project.godot,export_presets.cfg} "$stage/"
python3 - "$stage" <<'PY'
from pathlib import Path
import sys

stage = Path(sys.argv[1])
project = stage / "project.godot"
project.write_text(project.read_text().replace(
    'run/main_scene="res://scenes/exploration.tscn"',
    'run/main_scene="res://tests/vsl/ui/dialogue/demo.tscn"',
))
presets = stage / "export_presets.cfg"
presets.write_text(presets.read_text().replace(
    'include_filter="', 'include_filter="tests/vsl/*/fixtures/*.json,'
).replace('exclude_filter="tests/*,', 'exclude_filter="').replace(
    'html/head_include="<script src=\'indexed_db.js\'></script><script src=\'indexed_db_vsl.js\'></script>"',
    'html/head_include=""',
))
PY
"$godot" --headless --path "$stage" --import > "$output/import.log" 2>&1
if grep -E '^(SCRIPT )?ERROR:' "$output/import.log"; then
    exit 1
fi
"$godot" --headless --path "$stage" --export-release Web "$output/index.html" > "$output/export.log" 2>&1
for file in index.html index.pck index.wasm; do
    test -s "$output/$file"
done
printf '%s\n' "$output/index.html"
