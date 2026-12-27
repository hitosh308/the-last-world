#!/usr/bin/env python3
"""Export only the independently launched map trial to the ignored build directory."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from candidate_pack import DELTA_DIR, RESOURCE_DIR, stage_candidate, stage_delta

ROOT = Path(__file__).resolve().parents[3]
TRIAL = Path("tests/vsl/harbor-illustration")
BUILD = ROOT / "build/g1-harbor-art"
GODOT = os.environ.get("GODOT_BIN", "godot")
PLATFORMS = {"web": ("Web", "site/index.html"), "windows": ("Windows Desktop", "windows/HarborTrial.exe")}
RESOURCE_PATH = re.compile(r"""["']res://([^"'\n]+)["']""")


def trial_files():
    pending = [TRIAL / "prototype.tscn", Path("assets/fonts/OFL-NotoSansJP.txt")]
    files = set()
    while pending:
        relative = pending.pop()
        if relative in files:
            continue
        source = ROOT / relative
        if not source.is_file():
            raise FileNotFoundError(source)
        files.add(relative)
        if relative.suffix in {".gd", ".tscn", ".tres"}:
            for item in RESOURCE_PATH.findall(source.read_text(encoding="utf-8")):
                if (ROOT / item).is_file():
                    pending.append(Path(item))
    return files


def run_godot(project, output, log_name, *args):
    log = output / log_name
    with log.open("w", encoding="utf-8") as stream:
        result = subprocess.run([GODOT, "--headless", "--path", project, *args],
                                stdout=stream, stderr=subprocess.STDOUT, check=False)
    if result.returncode or re.search(r"^(?:SCRIPT )?ERROR:", log.read_text(encoding="utf-8"), re.M):
        raise SystemExit(f"Godot failed. See {log}")
    print(log)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=[*PLATFORMS, "all"], default="all", nargs="?")
    parser.add_argument("--candidate-pack", required=True, type=Path, help="Private owner-approved r002 ZIP")
    parser.add_argument("--delta-pack", required=True, type=Path, help="Private owner-approved r003 ZIP")
    parser.add_argument("--output", type=Path, help="Private build directory")
    args = parser.parse_args()
    targets = PLATFORMS if args.target == "all" else [args.target]
    output = args.output.resolve() if args.output else BUILD / "private-export"
    output.mkdir(parents=True, exist_ok=True)
    BUILD.parent.mkdir(parents=True, exist_ok=True)
    (BUILD.parent / ".gdignore").touch()
    with tempfile.TemporaryDirectory(dir=output, prefix="export-") as stage:
        project = Path(stage)
        files = trial_files()
        for relative in sorted(files):
            destination = project / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / relative, destination)
        config = (ROOT / "project.godot").read_text(encoding="utf-8")
        config = re.sub(r"^run/main_scene=.*$", f'run/main_scene="res://{TRIAL.as_posix()}/prototype.tscn"',
                        config, flags=re.M)
        config = re.sub(r'^config/icon=.*\n', '', config, flags=re.M)
        config = re.sub(r'^config/name=.*$', 'config/name="Astera Harbor Illustration Trial"', config, flags=re.M)
        (project / "project.godot").write_text(config, encoding="utf-8")
        pack_report = stage_candidate(args.candidate_pack, project)
        pack_report["r003"] = stage_delta(args.delta_pack, project, args.candidate_pack, pack_report)
        (output / "pack-verification.json").write_text(json.dumps(pack_report, indent=2) + "\n",
                                                       encoding="utf-8")
        files.add(DELTA_DIR / "index.json")
        files.update(path.relative_to(project) for path in (project / RESOURCE_DIR).glob("*.json"))
        include = ",".join(sorted(path.as_posix() for path in files if path.suffix in {".json", ".txt"}))
        presets = []
        for index, target in enumerate(targets):
            platform, _ = PLATFORMS[target]
            presets.append(f'''[preset.{index}]
name="{target}"
platform="{platform}"
runnable=true
export_filter="all_resources"
include_filter="{include}"
exclude_filter=""
script_export_mode=2

[preset.{index}.options]
variant/thread_support=false
html/canvas_resize_policy=2
html/focus_canvas_on_start=true
binary_format/architecture="x86_64"
application/modify_resources=false
''')
        (project / "export_presets.cfg").write_text("\n".join(presets), encoding="utf-8")
        run_godot(project, output, "export-import.log", "--import")
        run_godot(project, output, "verify-layout.log", "--", "--map-verify")
        run_godot(project, output, "verify-assets.log", "--", "--map-verify-art")
        for target in targets:
            destination = output / PLATFORMS[target][1]
            destination.parent.mkdir(parents=True, exist_ok=True)
            run_godot(project, output, f"export-{target}.log", "--export-release", target, str(destination))
            font_license = ROOT / "assets/fonts/OFL-NotoSansJP.txt"
            shutil.copyfile(font_license, destination.parent / font_license.name)
            print(destination)
            print(f"PCK bytes: {destination.with_suffix('.pck').stat().st_size}")


if __name__ == "__main__":
    main()
