"""Prepare an isolated ContentLoader manifest from 02 data and test-only inputs."""

import json
from pathlib import Path
import sys


def read(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def write(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return "res://" + path.as_posix()


def stage(directory):
    fixture = "res://tests/vsl/astera/fixtures"
    manifest = read("data/vsl/astera-manifest.json")
    tables = manifest["tables"]
    connections = read("docs/vsl/vsl-004b-01/asset-connections.json")
    tables["assets"] = write(directory / "assets.json", {
        "schema_version": 1,
        "records": connections["asset_defs"],
    })
    for table in ("cues", "party_presets"):
        tables[table] = f"{fixture}/{table}.json"
    tables["lynxes"] = "res://tests/vsl/contracts/fixtures/lynxes.json"
    for catalog, source in manifest["catalogs"].items():
        name = Path(source).name.removeprefix("astera-")
        manifest["catalogs"][catalog] = f"{fixture}/{name}"

    checkpoints = read(Path("tests/vsl/astera/fixtures/checkpoints.json"))
    tables["checkpoints"] = write(directory / "entry-only.json", {
        "schema_version": 1,
        "records": checkpoints["records"][:1],
    })
    write(directory / "manifest.json", manifest)

    for table in ("checkpoints", "rewards", "dialogues"):
        tables[table] = f"{fixture}/{table}.json"

    # These synthetic save and reward cases exercise boundaries without proposing
    # any of the test values for the official route.
    maps = read(tables["maps"].removeprefix("res://"))
    harbor = next(row for row in maps["records"] if row["id"] == "astera_harbor")
    harbor["spawns"].append({"id": "fixture_evacuation", "cell": [11, 12], "facing": "east"})
    tables["maps"] = write(directory / "maps.json", maps)

    events = read(tables["events"].removeprefix("res://"))
    by_id = {row["id"]: row["steps"] for row in events["records"]}
    by_id["vs_s02_evacuation"].extend([
        {"kind": "travel", "map_id": "astera_harbor", "spawn_id": "fixture_evacuation"},
        {"kind": "set_checkpoint", "checkpoint_id": "fixture_evacuation"},
    ])
    by_id["vs_s02_black_beast"][1:1] = [
        {"kind": "grant_reward", "reward_id": "fixture_beast_reward"},
        {"kind": "dialogue", "dialogue_id": "fixture_after_battle"},
    ]
    by_id["vs_s03_dawn"].extend([
        {"kind": "travel", "map_id": "astera_harbor", "spawn_id": "bakery_lane"},
        {"kind": "set_checkpoint", "checkpoint_id": "fixture_dawn"},
    ])
    tables["events"] = write(directory / "events.json", events)
    write(directory / "boundary-manifest.json", manifest)


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
