"""Export only the independent save spike, using a disposable copy of the project."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[3]
OUTPUT = ROOT / "build/proto-006a"
GODOT = os.environ.get("GODOT_BIN", "godot")
VERSION = "4.8.stable.official.6b1d9928d"


def replace_once(source, before, after):
    if source.count(before) != 1:
        raise SystemExit(f"Expected one template marker: {before}")
    return source.replace(before, after, 1)


def godot(project, *args):
    subprocess.run([GODOT, "--headless", "--path", str(project), *args], check=True)


def main():
    if subprocess.check_output([GODOT, "--version"], text=True).strip() != VERSION:
        raise SystemExit(f"Expected Godot {VERSION}")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="web-", dir=OUTPUT) as work:
        work = Path(work)
        project = work / "project"
        project.mkdir()
        for directory in ["assets", "data", "scenes", "src"]:
            shutil.copytree(ROOT / directory, project / directory)
        shutil.copytree(ROOT / "tests/save/spike", project / "tests/save/spike")
        config = (ROOT / "project.godot").read_text()
        config = replace_once(config, 'run/main_scene="res://scenes/exploration.tscn"',
                              'run/main_scene="res://tests/save/spike/spike.tscn"')
        config = replace_once(config, 'config/name="THE LAST WORLD ― 終焉の彼方 ―"',
                              'config/name="THE LAST WORLD PROTO-006A Save Spike"')
        (project / "project.godot").write_text(config)
        preset = (ROOT / "export_presets.cfg").read_text()
        preset = replace_once(preset, 'exclude_filter="tests/*,scripts/*,docs/*,build/*,data/battle/start_four.json"',
                              'exclude_filter="scripts/*,docs/*,build/*,data/battle/start_four.json"')
        (project / "export_presets.cfg").write_text(preset)

        export = work / "output"
        export.mkdir()
        godot(project, "--import")
        godot(project, "--export-release", "Web", str(export / "index.html"))
        script = export / "index.js"
        source = script.read_text()
        marker = 'Module["initFS"]=GodotFS.init;'
        bridge = (ROOT / "tests/save/spike/web_bridge.js").read_text()
        script.write_text(replace_once(source, marker, bridge + "\n" + marker))
        for artifact in ("index.html", "index.js", "index.pck", "index.wasm"):
            if (export / artifact).stat().st_size == 0:
                raise SystemExit(f"Empty artifact: {artifact}")
        shutil.copytree(export, OUTPUT / "web", dirs_exist_ok=True)
    print(f"PROTO-006A Web export: {OUTPUT / 'web'}")


if __name__ == "__main__":
    main()
