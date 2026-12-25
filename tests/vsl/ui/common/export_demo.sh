#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd)"
build="$root/build/horizon-preview"
project="$build/project"
godot="${GODOT_BIN:-godot}"
mkdir -p "$project" "$build/site"
touch "$root/build/.gdignore"

# Use an isolated project because the Web release templates disable scene path overrides.
for path in scenes/vsl/ui/common src/view/vsl/ui/common src/game/vsl/ui/common; do
    mkdir -p "$project/$path"
    cp -R "$root/$path/." "$project/$path/"
done

cat > "$project/project.godot" <<'GODOT'
config_version=5

[application]
config/name="HORIZON Common UI Demo"
run/main_scene="res://scenes/vsl/ui/common/horizon_demo.tscn"
config/features=PackedStringArray("4.8", "GL Compatibility")

[display]
window/size/viewport_width=1120
window/size/viewport_height=704

[rendering]
renderer/rendering_method="gl_compatibility"
renderer/rendering_method.mobile="gl_compatibility"
GODOT

cat > "$project/export_presets.cfg" <<'GODOT'
[preset.0]
name="Web"
platform="Web"
runnable=true
export_filter="all_resources"
include_filter=""
exclude_filter=""

[preset.0.options]
variant/thread_support=false
html/canvas_resize_policy=2
html/focus_canvas_on_start=true
GODOT

"$godot" --headless --path "$project" --import 2>&1 | tee "$build/import.log"
if grep -Eq '^(SCRIPT )?ERROR:' "$build/import.log"; then
    exit 1
fi
"$godot" --headless --path "$project" --export-release Web "$build/site/index.html"
cp "$root/assets/fonts/OFL-NotoSansJP.txt" "$build/site/"
