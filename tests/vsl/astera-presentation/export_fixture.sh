#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
build="$root/build/astera-fixture"
godot="${GODOT_BIN:-godot}"
mkdir -p "$build/site"
touch "$root/build/.gdignore"
project="$(mktemp -d "$build/project.XXXXXX")"
trap 'rm -rf -- "$project"' EXIT

for path in src scenes assets data tests/vsl/astera-presentation tests/vsl/contracts/fixtures; do
    mkdir -p "$project/$path"
    cp -R "$root/$path/." "$project/$path/"
done
sed 's|^run/main_scene=.*|run/main_scene="res://tests/vsl/astera-presentation/fixture.tscn"|' \
    "$root/project.godot" > "$project/project.godot"
cat > "$project/export_presets.cfg" <<'GODOT'
[preset.0]
name="Web"
platform="Web"
runnable=true
export_filter="all_resources"
include_filter="data/vsl/*.json,tests/vsl/astera-presentation/*.json,tests/vsl/contracts/fixtures/*.json"
exclude_filter=""

[preset.0.options]
variant/thread_support=false
html/head_include="<script src='indexed_db.js'></script><script src='indexed_db_vsl.js'></script>"
html/canvas_resize_policy=2
html/focus_canvas_on_start=true
GODOT

"$godot" --headless --path "$project" --import > "$build/import.log" 2>&1
if rg -n '^(SCRIPT )?ERROR:' "$build/import.log"; then
    exit 1
fi
"$godot" --headless --path "$project" --export-release Web "$build/site/index.html" > "$build/export.log" 2>&1
if rg -n '^(SCRIPT )?ERROR:' "$build/export.log"; then
    exit 1
fi
cp "$root/assets/fonts/OFL-NotoSansJP.txt" "$build/site/"
cp "$root/assets/save/indexed_db.js" "$root/assets/save/indexed_db_vsl.js" "$build/site/"
