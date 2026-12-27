#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.."
godot="${GODOT_BIN:-godot}"
mkdir -p build
touch build/.gdignore
probe="$(mktemp -d "$PWD/build/vsl-audio-web.XXXXXX")"
export XDG_CONFIG_HOME="$probe/config"
export XDG_CACHE_HOME="$probe/cache"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$probe/project/src/game/vsl/audio" "$probe/site"
mkdir -p "$probe/project/tests/vsl/audio"
cp src/game/vsl/audio/*.gd "$probe/project/src/game/vsl/audio/"
cp tests/vsl/audio/{silent_stream,web_probe}.gd "$probe/project/tests/vsl/audio/"

cat > "$probe/project/project.godot" <<'PROJECT'
config_version=5

[application]
config/name="VSL Audio Web Probe"
run/main_scene="res://probe.tscn"
config/features=PackedStringArray("4.8", "GL Compatibility")

[rendering]
renderer/rendering_method="gl_compatibility"
PROJECT

cat > "$probe/project/probe.tscn" <<'SCENE'
[gd_scene format=3]

[ext_resource type="Script" path="res://tests/vsl/audio/web_probe.gd" id="1"]

[node name="AudioProbe" type="Node"]
script = ExtResource("1")
SCENE

cat > "$probe/project/export_presets.cfg" <<'PRESET'
[preset.0]
name="Web"
platform="Web"
runnable=true
export_filter="all_resources"
include_filter=""
exclude_filter=""

[preset.0.options]
variant/thread_support=false
html/export_icon=false
html/canvas_resize_policy=2
html/focus_canvas_on_start=true
PRESET

run_logged() {
    local log="$1"
    shift
    if ! "$@" > "$log" 2>&1 || rg -q '^(SCRIPT )?ERROR:' "$log"; then
        cat "$log" >&2
        return 1
    fi
}
run_logged "$probe/import.log" "$godot" --headless --path "$probe/project" --import
run_logged "$probe/export.log" "$godot" --headless --path "$probe/project" \
    --export-release Web "$probe/site/index.html"
node tests/vsl/audio/chromium.mjs "$probe/site" 2>&1 | tee "$probe/chromium.log"
