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
    manifest = read("data/vsl/manifest.json")
    tables = manifest["tables"]
    tables["party_presets"] = f"{fixture}/party_presets.json"
    tables["lynxes"] = "res://tests/vsl/contracts/fixtures/lynxes.json"
    for table in ("arts", "encounter_tables", "equipment", "rewards"):
        tables[table] = "res://data/vsl/astera-empty.json"
    for catalog, source in manifest["catalogs"].items():
        name = Path(source).name.removeprefix("astera-g1-")
        manifest["catalogs"][catalog] = f"{fixture}/{name}"

    # This fixture uses substitute prologue catalogs. The production --g1 run
    # loads the unmodified manifest and covers the real battles through Chapter 1.
    for table in ("maps", "characters", "enemies", "encounters", "events"):
        rows = read(tables[table].removeprefix("res://"))
        prefixes = ("vs_s00_", "vs_s01_", "vs_s02_", "vs_s03_") if table == "events" else ("astera_",)
        rows["records"] = [row for row in rows["records"] if row["id"].startswith(prefixes)]
        tables[table] = write(directory / f"prologue-{table}.json", rows)

    checkpoints = read(Path("tests/vsl/astera/fixtures/checkpoints.json"))
    tables["checkpoints"] = write(directory / "entry-only.json", {
        "schema_version": 1,
        "records": checkpoints["records"][:1],
    })

    events = read(tables["events"].removeprefix("res://"))
    by_id = {row["id"]: row["steps"] for row in events["records"]}
    for steps in by_id.values():
        steps[:] = [step for step in steps if step["kind"] != "set_checkpoint"]
    tables["events"] = write(directory / "route-events.json", events)
    write(directory / "manifest.json", manifest)

    # The fault-injection pass substitutes explicit test-only checkpoints and rewards.
    for table in ("checkpoints", "rewards"):
        tables[table] = f"{fixture}/{table}.json"
    dialogue = read(tables["dialogues"].removeprefix("res://"))
    dialogue["records"] += read(Path("tests/vsl/astera/fixtures/dialogues.json"))["records"]
    tables["dialogues"] = write(directory / "dialogues.json", dialogue)

    evac = by_id["vs_s02_evacuation"]
    evac.append({"kind": "set_checkpoint", "checkpoint_id": "fixture_evacuation"})
    encounter = by_id["vs_s02_black_beast"]
    battle_index = next(i for i, step in enumerate(encounter) if step["kind"] == "battle")
    encounter[battle_index + 1:battle_index + 1] = [
        {"kind": "grant_reward", "reward_id": "fixture_beast_reward"},
        {"kind": "dialogue", "dialogue_id": "fixture_after_battle"},
    ]
    by_id["vs_s03_dawn"].extend([
        {"kind": "travel", "map_id": "astera_harbor", "spawn_id": "dawn"},
        {"kind": "set_checkpoint", "checkpoint_id": "fixture_dawn"},
    ])
    tables["events"] = write(directory / "events.json", events)
    write(directory / "boundary-manifest.json", manifest)


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
