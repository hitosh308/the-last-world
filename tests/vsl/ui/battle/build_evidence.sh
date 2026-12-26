#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
godot="${GODOT_BIN:-godot}"
fixture="${1:-evidence}"
case "$fixture" in
    evidence|astera_formation) ;;
    *) echo "Usage: $0 [evidence|astera_formation]" >&2; exit 2 ;;
esac
mkdir -p "$root/build"
touch "$root/build/.gdignore"
stage="$(mktemp -d "$root/build/horizon-battle-web.XXXXXX")"
mkdir -p "$stage/tests/vsl/ui/battle" "$stage/web"
cp -a "$root"/{project.godot,export_presets.cfg,assets,data,scenes,src} "$stage/"
cp "$root"/tests/vsl/ui/battle/"$fixture".{tscn,gd} "$stage/tests/vsl/ui/battle/"
touch "$stage/web/.gdignore"

# Give the fixture the browser's actual logical area to test the responsive layout.
# The production preset and project never boot this fixture.
python3 - "$stage" "$fixture" <<'PY'
from pathlib import Path
import re
import sys

stage = Path(sys.argv[1])
fixture = sys.argv[2]
project = stage / "project.godot"
text = re.sub(r'^run/main_scene=.*$', f'run/main_scene="res://tests/vsl/ui/battle/{fixture}.tscn"',
              project.read_text(), flags=re.M)
text = text.replace('window/stretch/mode="canvas_items"', 'window/stretch/mode="disabled"')
project.write_text(text)
preset = stage / "export_presets.cfg"
text = preset.read_text().replace('exclude_filter="tests/*,', 'exclude_filter="')
text = re.sub(r'^html/head_include=.*$', 'html/head_include=""', text, flags=re.M)
preset.write_text(text)
PY

"$godot" --headless --path "$stage" --import > "$stage/import.log" 2>&1
if rg -q '^(SCRIPT )?ERROR:' "$stage/import.log"; then
    cat "$stage/import.log"
    exit 1
fi
"$godot" --headless --path "$stage" --export-release Web "$stage/web/index.html" > "$stage/export.log" 2>&1
if rg -q '^(SCRIPT )?ERROR:' "$stage/export.log"; then
    cat "$stage/export.log"
    exit 1
fi
test -s "$stage/web/index.pck"
printf '%s\n' "$stage/web"
