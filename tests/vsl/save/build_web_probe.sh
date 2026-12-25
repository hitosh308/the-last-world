#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.."
root="$PWD"
godot="${GODOT_BIN:-godot}"
mkdir -p build
touch build/.gdignore
probe="$(mktemp -d "$root/build/vsl-save-web-probe.XXXXXX")"
mkdir -p "$probe/project" "$probe/site"
git archive HEAD | tar -x -C "$probe/project"
cp src/data/vsl/{save_codec,save_service,slot_store}.gd* "$probe/project/src/data/vsl/"
mkdir -p "$probe/project/tests/vsl/save"
cp tests/vsl/save/web_probe.gd* "$probe/project/tests/vsl/save/"
export probe
python3 - <<'PY'
from pathlib import Path
import os
import re

root = Path(os.environ["probe"]) / "project"
project = root / "project.godot"
project.write_text(re.sub(r'^run/main_scene=.*$', 'run/main_scene="res://tests/vsl/save/web_probe.tscn"',
                          project.read_text(), count=1, flags=re.M))
presets = root / "export_presets.cfg"
config = re.sub(r'^include_filter="([^"]*)"$', r'include_filter="\1,tests/vsl/contracts/fixtures/*.json"',
                presets.read_text(), count=1, flags=re.M)
config = config.replace('exclude_filter="tests/*,', 'exclude_filter="')
config = config.replace("<script src='indexed_db.js'></script>",
                        "<script src='indexed_db.js'></script><script src='indexed_db_vsl.js'></script>")
presets.write_text(config)
(root / "tests/vsl/save/web_probe.tscn").write_text(
    '[gd_scene load_steps=2 format=3]\n\n'
    '[ext_resource type="Script" path="res://tests/vsl/save/web_probe.gd" id="1"]\n\n'
    '[node name="SaveProbe" type="Node"]\nscript = ExtResource("1")\n'
)
PY
"$godot" --headless --path "$probe/project" --import > "$probe/import.log" 2>&1
"$godot" --headless --path "$probe/project" --export-release Web "$probe/site/index.html" > "$probe/export.log" 2>&1
cp assets/save/indexed_db{,_vsl}.js "$probe/site/"
printf '%s\n' "$probe/site"
