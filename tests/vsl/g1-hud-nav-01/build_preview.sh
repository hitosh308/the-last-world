#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
godot="${GODOT_BIN:-godot}"
mkdir -p "$root/build"
stage="$(mktemp -d "$root/build/hud-comparison.XXXXXX")"
fixture="tests/vsl/g1-hud-nav-01"
mkdir -p "$stage/$fixture" "$stage/web"
touch "$stage/web/.gdignore"
cp -a "$root"/{project.godot,export_presets.cfg,assets,data,scenes,src} "$stage/"
cp "$root/$fixture"/{exit_guidance,harbor_cases,minimap_model,minimap_panel,preview}.gd "$stage/$fixture/"
cp "$root/$fixture/preview.tscn" "$stage/$fixture/"

python3 - "$stage" "$fixture" <<'PY'
from pathlib import Path
import re
import sys

stage = Path(sys.argv[1])
fixture = sys.argv[2]
project = stage / "project.godot"
text = re.sub(r'^run/main_scene=.*$', f'run/main_scene="res://{fixture}/preview.tscn"',
              project.read_text(), flags=re.M)
project.write_text(text)
preset = stage / "export_presets.cfg"
text = preset.read_text().replace('exclude_filter="tests/*,', 'exclude_filter="')
text = re.sub(r'^html/head_include=.*$', 'html/head_include=""', text, flags=re.M)
preset.write_text(text)
PY

"$godot" --headless --path "$stage" --import > "$stage/import.log" 2>&1
if rg -q '^(SCRIPT )?ERROR:' "$stage/import.log"; then
    cat "$stage/import.log" >&2
    exit 1
fi
"$godot" --headless --path "$stage" --export-release Web "$stage/web/index.html" > "$stage/export.log" 2>&1
if rg -q '^(SCRIPT )?ERROR:' "$stage/export.log"; then
    cat "$stage/export.log" >&2
    exit 1
fi
cp "$root/assets/fonts/OFL-NotoSansJP.txt" "$stage/web/"
test -s "$stage/web/index.pck"
printf '%s\n' "$stage/web"
