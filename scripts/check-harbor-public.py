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
    options.add_argument("--require-publication-gate", action="store_true",
                         help="Require a recorded publication decision before producing a public artifact")
    args = options.parse_args()
    tracked = git_paths("ls-files")
    registry = json.loads((ROOT / ASSETS / "registry.json").read_text(encoding="utf-8"))
    reject(registry["schema_version"] != 1, "Unexpected harbor art registry schema")
    rows = registry["assets"]
    contract_path = ROOT / "src/view/vsl/ui/exploration/illustrated/required_assets.json"
    contract = json.loads(contract_path.read_text(encoding="utf-8"))
    required = set(contract["keys"] + contract["trial_keys"])
    rights_path = ROOT / ASSETS / "RIGHTS.json"
    rights = json.loads(rights_path.read_text(encoding="utf-8"))
    reject(rights["schema_version"] != 1, "Unexpected harbor art rights schema")
    records = rights["records"]
    if args.require_publication_gate and rows:
        reject(rights.get("publication_gate_passed") is not True or not rights.get("publication_review_reference")
               or rights.get("publication_scope") not in ("development_review", "product_release"),
               "Owner publication gate is still pending for the R3 harbor PNGs")
    decisions = {row["id"]: row for row in records}
    reject(len(decisions) != len(records), "Duplicate harbor rights record ID")
    approved = set()
    used_decisions = set()
    keys = set()
    candidate_ids = set()
    for row in rows:
        ref = decisions.get(row["rights_ref"], {})
        res = row["res_path"]
        asset = res.removeprefix("res://")
        reject(not res.startswith("res://" + ASSETS) or ".." in PurePosixPath(asset).parts or "\\" in asset
               or PurePosixPath(asset).suffix != ".png" or asset not in tracked, f"Invalid public harbor path: {asset}")
        reject(row["key"] not in required, f"Unused or alternate harbor texture: {row['key']}")
        reject(row["key"] in keys or asset in approved, f"Duplicate public harbor path or key: {asset}")
        source = ROOT / asset
        reject(source.is_symlink(), f"Symlink in public harbor set: {asset}")
        with source.open("rb") as stream:
            reject(stream.read(8) != b"\x89PNG\r\n\x1a\n", f"Not a PNG: {asset}")
            stream.seek(0)
            digest = file_digest(stream, "sha256").hexdigest()
        reject(row["status"] != "approved" or row["sha256"] != digest or ref.get("sha256") != digest
               or ref.get("bytes") != source.stat().st_size or not ref.get("candidate_id")
               or ref.get("revision") not in ("r002", "r003") or not ref.get("source_path")
               or ref.get("path") != asset or ref.get("github_publication") != "conditional"
               or ref.get("game_distribution") != "conditional" or ref.get("standalone_redistribution") is not False
               or not ref.get("source") or ref.get("decision_reference") != rights.get("decision_reference"), f"Missing hash-scoped rights: {asset}")
        candidate_id = ref["candidate_id"]
        revision = ref["revision"]
        path_from_source = ref["source_path"].removeprefix("assets/vsl/astera/exploration_illustrated_trial_" + revision + "/")
        expected_key = ("r003/" if revision == "r003" else "") + path_from_source
        reject(candidate_id in candidate_ids or row["key"] != expected_key
               or asset != ASSETS + revision + "/" + path_from_source, f"Source path or ID mismatch: {asset}")
        candidate_ids.add(candidate_id)
        approved.add(asset)
        keys.add(row["key"])
        used_decisions.add(row["rights_ref"])
    reject(used_decisions != set(decisions), "Unreferenced rights records in the public harbor set")
    allowed = {ASSETS + "registry.json", ASSETS + "RIGHTS.json"}
    if approved:
        reject(not rights.get("decision_reference") or len(rights.get("decision_sha256", "")) != 64,
               "Missing owner decision and decision hash")
        reject(keys != required, "Incomplete public harbor set")
        visual_config = {ASSETS + item for item in ("layout.json", "animation.json")}
        reject(not visual_config <= tracked, "Missing tracked harbor rendering configuration")
        allowed.update(visual_config)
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
