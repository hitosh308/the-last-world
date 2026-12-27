#!/usr/bin/env python3
"""Prepare ignored local art for the VS Code preview without changing tracked files."""
import argparse
import json
from pathlib import Path
import shutil
import tempfile

from candidate_pack import DELTA_DIR, RESOURCE_DIR, stage_candidate, stage_delta
from export_trial import BUILD, ROOT


def stage(base, delta, destination):
    (ROOT / "build").mkdir(exist_ok=True)
    (ROOT / "build/.gdignore").touch()
    destination.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="harbor-art-", dir=destination) as scratch:
        source = Path(scratch)
        report = stage_candidate(base, source)
        report["r003"] = stage_delta(delta, source, base, report)
        for relative in (RESOURCE_DIR, DELTA_DIR):
            target = destination / relative.name
            if target.exists():
                shutil.rmtree(target)
            (source / relative).rename(target)
        (destination / "pack-verification.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidate-pack", required=True, type=Path)
    parser.add_argument("--delta-pack", required=True, type=Path)
    arguments = parser.parse_args()
    stage(arguments.candidate_pack, arguments.delta_pack, BUILD)
