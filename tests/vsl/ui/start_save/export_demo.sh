#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.."
root="$PWD"
godot="${GODOT_BIN:-godot}"
mkdir -p build
touch build/.gdignore
preview="$(mktemp -d "$root/build/ui-imp-02-web.XXXXXX")"
mkdir -p "$preview/project" "$preview/site"
git archive HEAD | tar -x -C "$preview/project"
for path in scenes/vsl/ui/start_save src/game/vsl/ui/start_save src/view/vsl/ui/start_save tests/vsl/ui/start_save; do
    mkdir -p "$preview/project/$path"
    cp -R "$path/." "$preview/project/$path/"
done
python3 - "$preview/project" <<'PY'
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
project = root / "project.godot"
config = re.sub(r'^run/main_scene=.*$', 'run/main_scene="res://tests/vsl/ui/start_save/demo.tscn"',
                project.read_text(), count=1, flags=re.M)
project.write_text(config.replace('window/stretch/mode="canvas_items"\n', ''))
presets = root / "export_presets.cfg"
config = re.sub(r'^include_filter="([^"]*)"$', r'include_filter="\1,tests/vsl/**/*.json,tests/vsl/ui/start_save/full_roster.bin"',
                presets.read_text(), count=1, flags=re.M)
presets.write_text(config.replace('exclude_filter="tests/*,', 'exclude_filter="'))
PY
"$godot" --headless --path "$preview/project" --import > "$preview/import.log" 2>&1
if grep -E '^(SCRIPT )?ERROR:' "$preview/import.log"; then
    exit 1
fi
"$godot" --headless --path "$preview/project" --script res://tests/vsl/ui/start_save/build_roster.gd > "$preview/fixture.log" 2>&1
test -s "$preview/project/tests/vsl/ui/start_save/full_roster.bin"
"$godot" --headless --path "$preview/project" --export-release Web "$preview/site/index.html" > "$preview/export.log" 2>&1
cp assets/save/indexed_db{,_vsl}.js assets/fonts/OFL-NotoSansJP.txt "$preview/site/"
printf '%s\n' "$preview/site"
