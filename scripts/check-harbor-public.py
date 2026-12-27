#!/usr/bin/env python3
"""Validate the public harbor registry and reject candidate or audio files in an integration diff."""
import argparse
from hashlib import file_digest
import json
from pathlib import Path, PurePosixPath
import subprocess

ROOT = Path(__file__).resolve().parents[1]
ASSETS = "assets/vsl/astera/harbor_illustration/"
AUDIO = {".wav", ".ogg", ".mp3", ".flac", ".opus", ".m4a", ".mid", ".aiff", ".aac", ".wma", ".oggvorbis", ".ogv"}
PRIVATE_NAMES = {"private_r002", "private_r003", "candidate_payload", "source_reference", "private_review"}
GENERATED_NAMES = {"visual_fixture_r003.json", "candidate_manifest_r003.json", "asset_register_r003.csv",
                   "candidate_manifest.json", "asset_register.csv"}


def git_paths(*args):
    data = subprocess.check_output(["git", *args, "-z"], cwd=ROOT)
    return set(filter(None, data.decode("utf-8").split("\0")))


def reject(condition, detail):
    if condition:
        raise SystemExit(detail)


def main():
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("--base", help="Compare all integrated changes with this already-reviewed commit")
    args = options.parse_args()
    tracked = git_paths("ls-files")
    registry = json.loads((ROOT / ASSETS / "registry.json").read_text(encoding="utf-8"))
    reject(registry["schema_version"] != 1, "Unexpected harbor art registry schema")
    rows = registry["assets"]
    required = set(json.loads((ROOT / "src/view/vsl/ui/exploration/illustrated/required_assets.json").read_text())["keys"])
    rights_path = ROOT / ASSETS / "RIGHTS.json"
    rights = json.loads(rights_path.read_text(encoding="utf-8"))
    reject(rights["schema_version"] != 1, "Unexpected harbor art rights schema")
    records = rights["records"]
    decisions = {row["id"]: row for row in records}
    reject(len(decisions) != len(records), "Duplicate harbor rights record ID")
    approved = set()
    used_decisions = set()
    keys = set()
    for row in rows:
        ref = decisions.get(row["rights_ref"], {})
        res = row["res_path"]
        asset = res.removeprefix("res://")
        reject(not res.startswith("res://" + ASSETS) or ".." in PurePosixPath(asset).parts or "\\" in asset
               or PurePosixPath(asset).suffix != ".png" or asset not in tracked, f"Invalid public harbor path: {asset}")
        reject(row["key"] not in required, f"Unused or alternate harbor texture: {row['key']}")
        reject(row["key"] in keys or asset in approved, f"Duplicate public harbor path or key: {asset}")
        with (ROOT / asset).open("rb") as stream:
            digest = file_digest(stream, "sha256").hexdigest()
        reject(row["status"] != "approved" or row["sha256"] != digest or ref.get("sha256") != digest
               or ref.get("path") != asset or ref.get("github_publication") is not True
               or ref.get("game_distribution") is not True
               or not ref.get("source") or not ref.get("decision_reference"), f"Missing hash-scoped rights: {asset}")
        approved.add(asset)
        keys.add(row["key"])
        used_decisions.add(row["rights_ref"])
    reject(used_decisions != set(decisions), "Unreferenced rights records in the public harbor set")
    allowed = {ASSETS + "registry.json", ASSETS + "RIGHTS.json"}
    if approved:
        allowed.update(ASSETS + item for item in ("layout.json", "animation.json"))
    for name in sorted(tracked):
        path = PurePosixPath(name)
        reject(set(path.parts) & PRIVATE_NAMES or path.name in GENERATED_NAMES, f"Private material tracked: {name}")
        reject(name.startswith(ASSETS) and name not in approved | allowed, f"Unregistered harbor file: {name}")
    if args.base:
        changed = git_paths("diff", "--name-only", "--diff-filter=ACMR", args.base)
        for name in sorted(changed):
            suffix = PurePosixPath(name).suffix.lower()
            reject(suffix in AUDIO or "/audio/" in name or "/music/" in name, f"Audio not authorized in harbor integration: {name}")
            reject(suffix in (".png", ".webp", ".jpg", ".jpeg", ".gif", ".zip", ".pck", ".wasm", ".exe")
                   and name not in approved, f"New binary outside approved harbor set: {name}")
    print(f"Harbor public registry verified: {len(approved)} approved textures")


if __name__ == "__main__":
    main()
