"""Verify and stage the approved private r002 input for the isolated export."""
from collections import Counter
import hashlib
import json
from pathlib import Path, PurePosixPath
import struct
from zipfile import ZipFile

RESOURCE_DIR = Path("tests/vsl/harbor-illustration/private_r002")
COUNTS = {
    "terrain_macro": 17, "terrain_cell": 64,
    "structure": 13, "equipment": 5, "foreground": 4, "decoration": 3,
    "water_fx": 4, "lighting": 1, "shadow": 3, "character": 48, "sprite_atlas": 3,
}
DIRECTIONS = ["south", "west", "east", "north"]
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def read_json(archive, name):
    return json.loads(archive.read(f"handoff/{name}.json"))


def require(condition, message):
    if not condition:
        raise ValueError(message)


def stage_candidate(pack, project):
    destination = project / RESOURCE_DIR
    with ZipFile(pack) as archive:
        require(len(set(archive.namelist())) == len(archive.namelist()), "Duplicate ZIP entry")
        manifest = read_json(archive, "candidate_manifest")
        layout = read_json(archive, "layout_preview")
        animation = read_json(archive, "animation_preview")
        require((manifest["task"], manifest["revision"]) == ("G1-MAP-ART-01", "r002"), "Expected r002")
        rows = manifest["assets"]
        counts = Counter(row["category"] for row in rows)
        require(counts == COUNTS, f"Unexpected candidate inventory {counts}")
        by_name = {row["asset"]: row for row in rows}
        require(len(rows) == len(by_name) == len({row["candidate_id"] for row in rows}) == 165,
                "Expected 165 unique candidate assets")
        prefix = manifest["asset_root"].rstrip("/") + "/"
        require({name for name in archive.namelist() if name.startswith(prefix)}
                == {prefix + name for name in by_name}, "Manifest and ZIP PNG entries differ")
        for row in rows:
            relative = PurePosixPath(row["asset"])
            require(not relative.is_absolute() and ".." not in relative.parts and "\\" not in row["asset"]
                    and relative.suffix == ".png", f"Invalid candidate path {relative}")
            raw = archive.read(prefix + row["asset"])
            require(raw[:16] == PNG_SIGNATURE + b"\x00\x00\x00\x0dIHDR",
                    f"Invalid PNG header {relative}")
            width, height, bit_depth, color_type = struct.unpack(">IIBB", raw[16:26])
            require([width, height] == row["size_px"] and (bit_depth, color_type) == (8, 6),
                    f"Invalid RGBA8 dimensions {relative}")
            require(all(0 <= value < limit for value, limit in zip(row["anchor_px"], (width, height))),
                    f"Invalid anchor {relative}")
            require(len(raw) == row["bytes"] and hashlib.sha256(raw).hexdigest() == row["sha256"],
                    f"Hash or size mismatch {relative}")
            file = destination / relative
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(raw)

        require(layout["map_size_cells"] == [34, 19] and layout["cell_logical"] == 24
                and layout["cell_texture_px"] == 96, "Unexpected preview geometry")
        require(layout["status"] == "prototype_art_fixture_not_collision_or_events",
                "Layout must be display-only")
        cells = set()
        for tile in layout["tiles"]:
            asset = by_name[tile["asset"]]
            width, height = asset["size_px"]
            x, y, w, h = tile["region_px"] or [0, 0, width, height]
            require(w == h == 96 and x % 96 == y % 96 == 0 and x >= 0 and y >= 0
                    and x + w <= width and y + h <= height, f"Invalid tile region {tile}")
            require((tile["x"], tile["y"]) not in cells, f"Duplicate terrain cell {tile}")
            cells.add((tile["x"], tile["y"]))
        require(all(item["asset"] in by_name for item in layout["placements"]), "Missing prop asset")
        for actor_id in ("kai", "lux", "npc"):
            row = animation["characters"][actor_id]
            require(row["frame_px"] == [192, 192] and row["anchor_px"] == [96, 168]
                    and row["directions"] == DIRECTIONS and row["phase_sequence"] == [0, 1, 2, 3]
                    and row["idle_phase"] == 0 and row["flip_forbidden"]
                    and by_name[row["sheet"]]["size_px"] == [768, 768], f"Invalid atlas {actor_id}")
        require(len(animation["water"]["frames"]) == 4
                and all(name in by_name for name in animation["water"]["frames"]), "Invalid foam frames")

        # Export the render inputs only. Retain the source ZIP and review documents in the workspace.
        documents = {"index": {name: {"size_px": row["size_px"], "anchor_px": row["anchor_px"]}
                               for name, row in by_name.items()},
                     "layout_preview": layout, "animation_preview": animation}
        for name, document in documents.items():
            (destination / f"{name}.json").write_text(json.dumps(document, ensure_ascii=False), encoding="utf-8")
    with pack.open("rb") as source:
        archive_digest = hashlib.file_digest(source, "sha256").hexdigest()
    return {"revision": "r002", "assets": len(rows), "png_bytes": sum(row["bytes"] for row in rows),
            "archive_sha256": archive_digest,
            "categories": dict(counts), "tiles": len(cells), "preview_placements": len(layout["placements"])}


DELTA_DIR = RESOURCE_DIR.parent / "private_r003"


def stage_delta(pack, project, base_pack, base_report):
    """Stage only the 37 declared PNGs. The art fixture is review input."""
    from io import BytesIO
    from PIL import Image

    with ZipFile(base_pack) as base, ZipFile(pack) as archive:
        require(archive.testzip() is None and len(set(archive.namelist())) == len(archive.namelist()),
                "Damaged or duplicate r003 archive entry")
        source_manifest = read_json(base, "candidate_manifest")
        manifest = read_json(archive, "candidate_manifest_r003")
        require((manifest["task"], manifest["revision"], manifest["base_asset_count"])
                == ("G1-MAP-ART-01-R3", "r003", 165), "Expected the r003 harbor delta")
        original_r002 = manifest["base_pack_sha256"]
        require(source_manifest["asset_root"].removeprefix("candidate_payload/") == manifest["base_asset_root"],
                "Different r002 asset root")
        if base_report["archive_sha256"] != original_r002:
            # The private R2 release used the documented lightweight version of the same candidate payload.
            note = base.read("TRIAL_DELIVERY_NOTE.md").decode("utf-8")
            require(original_r002 in note and "165" in note, "r002 light package lacks provenance")
        rows = manifest["assets"]
        by_asset = {row["asset"]: row for row in rows}
        require(len(rows) == len(by_asset) == len({row["candidate_id"] for row in rows}) == 37, "Expected 37 unique r003 assets")
        base_hashes = {row["asset"]: row["sha256"] for row in source_manifest["assets"]}
        delta_hashes = {row["asset"]: row["sha256"] for row in rows}
        prefix = "candidate_payload/assets/vsl/astera/exploration_illustrated_trial_r003/"
        png_members = {name for name in archive.namelist() if name.startswith(prefix) and not name.endswith("/")}
        require(png_members == {prefix + key for key in by_asset}, "r003 archive and manifest entries differ")
        index = {}
        for name, row in by_asset.items():
            relative = PurePosixPath(name)
            require(not relative.is_absolute() and ".." not in relative.parts and "\\" not in name
                    and relative.suffix == ".png" and row["path"] == (prefix + name).removeprefix("candidate_payload/"),
                    f"Invalid delta path: {name}")
            raw = archive.read(prefix + name)
            require(len(raw) == row["bytes"] and hashlib.sha256(raw).hexdigest() == row["sha256"],
                    f"Wrong bytes for {name}")
            image = Image.open(BytesIO(raw))
            alpha = image.getchannel("A")
            require(image.format == "PNG" and image.mode == "RGBA" and list(image.size) == row["size_px"]
                    and list(alpha.point(lambda value: 255 if value >= 32 else 0).getbbox() or ()) == row["alpha_bounds_px"]
                    and list(alpha.getextrema()) == row["alpha_extrema"], f"Wrong dimensions, format or alpha for {name}")
            # The east wall intentionally anchors at the bottom-exclusive image edge.
            require(len(row["anchor_px"]) == 2 and all(0 <= coord <= size
                    for coord, size in zip(row["anchor_px"], image.size)), f"Invalid anchor for {name}")
            for source in row["sources"]:
                if source["type"] == "AI_generated_sheet":
                    data = archive.read(f'source_reference/{source["name"]}.png')
                    expected = hashlib.sha256(data).hexdigest()
                else:
                    catalog = base_hashes if source["type"] == "r002_derivative" else delta_hashes
                    expected = catalog.get(source["asset"])
                require(expected == source["sha256"], f"Wrong source hash for {name}")
            require(not any(row[key] for key in ("formal_approved", "commercial_approved", "public_git_approved",
                                                 "standalone_redistribution_approved")), f"Unexpected rights for {name}")
            file = project / DELTA_DIR / name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(raw)
            index[name] = {"size_px": row["size_px"], "anchor_px": row["anchor_px"]}
        (project / DELTA_DIR / "index.json").write_text(json.dumps(index) + "\n", encoding="utf-8")
    with pack.open("rb") as stream:
        archive_hash = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"assets": len(index), "archive_sha256": archive_hash, "r002_original_sha256": original_r002,
            "r002_verified_candidate_count": len(base_hashes), "r002_input_sha256": base_report["archive_sha256"],
            "png_bytes": sum(row["bytes"] for row in rows)}
