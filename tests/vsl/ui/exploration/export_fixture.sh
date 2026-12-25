#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd)"
build="$root/build/h2-preview"
godot="${GODOT_BIN:-godot}"
mkdir -p "$build/site"
project="$(mktemp -d "$build/project.XXXXXX")"
trap 'rm -rf -- "$project"' EXIT
touch "$root/build/.gdignore"

# Use the normal renderer and stretch settings, and change the entrypoint in this copy.
# The repository's production export settings keep the test scene and resources out.
for path in src scenes assets tests/vsl/contracts/fixtures tests/vsl/events/fixtures tests/vsl/ui/exploration; do
    mkdir -p "$project/$path"
    cp -R "$root/$path/." "$project/$path/"
done
cp "$root"/tests/vsl/contracts/mock_ports.gd* "$project/tests/vsl/contracts/"
if [[ -d "$root/data" ]]; then
    cp -R "$root/data" "$project/"
fi
sed 's|^run/main_scene=.*|run/main_scene="res://tests/vsl/ui/exploration/fixture.tscn"|' \
    "$root/project.godot" > "$project/project.godot"

cat > "$project/export_presets.cfg" <<'GODOT'
[preset.0]
name="Web"
platform="Web"
runnable=true
export_filter="all_resources"
include_filter="tests/vsl/ui/exploration/fixtures/*.json,tests/vsl/contracts/fixtures/*.json,tests/vsl/events/fixtures/*.json"
exclude_filter="tests/vsl/ui/exploration/run.gd"

[preset.0.options]
variant/thread_support=false
html/canvas_resize_policy=2
html/focus_canvas_on_start=true
GODOT

# Godot's selected-scene export can omit preload dependencies and JSON-referenced textures.
# Export the staged project with its deliberately included test data and resources.
"$godot" --headless --path "$project" --import 2>&1 | tee "$build/import.log"
if grep -Eq '^(SCRIPT )?ERROR:' "$build/import.log"; then
    exit 1
fi
"$godot" --headless --path "$project" --export-release Web "$build/site/index.html"
cp "$root/assets/fonts/OFL-NotoSansJP.txt" "$build/site/"
