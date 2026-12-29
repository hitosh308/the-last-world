#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
godot="${GODOT_BIN:-$root/.godot-toolchain/Godot_v4.8-stable_linux.x86_64}"
mkdir -p build
touch build/.gdignore
stage="$(mktemp -d build/astera-check.XXXXXX)"
trap 'rm -rf -- "$stage"' EXIT

python3 tests/vsl/astera/stage_fixture.py "$stage"
export XDG_DATA_HOME="$root/$stage/profile"
export XDG_CONFIG_HOME="$root/$stage/config"
if ! "$godot" --headless --path "$root" --import >"$stage/import.log" 2>&1 \
        || grep -qE '^(SCRIPT )?ERROR:' "$stage/import.log"; then
    cat "$stage/import.log" >&2
    exit 1
fi
"$godot" --headless --path "$root" --script res://tests/vsl/astera/run.gd -- "res://$stage/manifest.json" "res://$stage/boundary-manifest.json" 2>&1 | tee "$stage/run.log"
if grep -E '^(SCRIPT )?ERROR:' "$stage/run.log"; then
    exit 1
fi

# The official route has its own content version and must write to a fresh profile.
official_args=(--g1)
if [[ -n "${VSL_TRIAL_EVIDENCE_DIR:-}" ]]; then
    official_args+=("--trial-dir=$VSL_TRIAL_EVIDENCE_DIR")
fi
XDG_DATA_HOME="$root/$stage/g1-profile" "$godot" --headless --path "$root" \
    --script res://tests/vsl/astera/run.gd -- "${official_args[@]}" 2>&1 | tee "$stage/g1.log"
if grep -E '^(SCRIPT )?ERROR:' "$stage/g1.log"; then
    exit 1
fi

XDG_DATA_HOME="$root/$stage/controls-profile" "$godot" --headless --path "$root" \
    --script res://tests/vsl/astera/controls.gd -- --mode=vsl 2>&1 | tee "$stage/controls.log"
if grep -E '^(SCRIPT )?ERROR:' "$stage/controls.log"; then
    exit 1
fi
