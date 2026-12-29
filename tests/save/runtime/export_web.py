"""Export the service spike without modifying the Godot Web template."""

from pathlib import Path
import re
import runpy
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[3]
OUTPUT = ROOT / "build/proto-006b"
SPIKE = runpy.run_path(str(ROOT / "tests/save/spike/export_web.py"))
godot = SPIKE["godot"]
replace_once = SPIKE["replace_once"]


def main():
    if subprocess.check_output([SPIKE["GODOT"], "--version"], text=True).strip() != SPIKE["VERSION"]:
        raise SystemExit(f"Expected Godot {SPIKE['VERSION']}")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="web-", dir=OUTPUT) as work:
        work = Path(work)
        project = work / "project"
        project.mkdir()
        for directory in ["assets", "data", "scenes", "src", "tests/save"]:
            shutil.copytree(ROOT / directory, project / directory)
        config = (ROOT / "project.godot").read_text()
        config = replace_once(config, 'run/main_scene="res://scenes/exploration.tscn"',
                              'run/main_scene="res://tests/save/runtime/spike.tscn"')
        config = replace_once(config, 'config/name="THE LAST WORLD ― 終焉の彼方 ―"',
                              'config/name="THE LAST WORLD PROTO-006B Save Spike"')
        (project / "project.godot").write_text(config)
        preset = (ROOT / "export_presets.cfg").read_text()
        preset = replace_once(preset, 'exclude_filter="tests/*,', 'exclude_filter="')
        preset, heads = re.subn(r'^(html/head_include=".*)"$',
                                lambda match: match[1] + "<script src='harness.js'></script>\"",
                                preset, flags=re.MULTILINE)
        if heads != 1:
            raise SystemExit("Expected one Web HTML head in the export preset")
        (project / "export_presets.cfg").write_text(preset)

        export = work / "output"
        export.mkdir()
        godot(project, "--import")
        godot(project, "--export-release", "Web", str(export / "index.html"))
        for bridge in ("indexed_db.js", "indexed_db_vsl.js"):
            shutil.copyfile(ROOT / "assets/save" / bridge, export / bridge)
        shutil.copyfile(ROOT / "tests/save/runtime/harness.js", export / "harness.js")
        shutil.copytree(export, OUTPUT / "web", dirs_exist_ok=True)
    print(f"PROTO-006B Web export: {OUTPUT / 'web'}")


if __name__ == "__main__":
    main()
