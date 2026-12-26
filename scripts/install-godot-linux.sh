#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
toolchain="${GODOT_TOOLCHAIN_DIR:-$root/.godot-toolchain}"
templates="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/4.8.stable"
release="https://github.com/godotengine/godot-builds/releases/download/4.8-stable"
engine="Godot_v4.8-stable_linux.x86_64"
archive="Godot_v4.8-stable_export_templates.tpz"

case "${1:-}" in
    "") assets=("$engine.zip" "$archive") ;;
    --engine-only) assets=("$engine.zip") ;;
    *) echo "Usage: $0 [--engine-only]" >&2; exit 2 ;;
esac

mkdir -p -- "$toolchain"
cd -- "$toolchain"

for asset in "${assets[@]}"; do
    if [[ ! -f "$asset" ]]; then
        curl --fail --silent --show-error --location --retry 3 "$release/$asset" -o "$asset.part"
        mv -- "$asset.part" "$asset"
    fi
    awk -v asset="$asset" '$2 == asset { print }' "$root/scripts/godot-4.8.sha512" | sha512sum --check --strict
done

unzip -p "$engine.zip" "$engine" > "$engine"
chmod +x -- "$engine"
[[ "$("./$engine" --version)" == 4.8.stable.official.6b1d9928d ]]
if [[ "${1:-}" == --engine-only ]]; then
    exit 0
fi

mkdir -p -- "$templates"
[[ "$(unzip -p "$archive" templates/version.txt)" == 4.8.stable ]]
unzip -j -o "$archive" templates/version.txt templates/web_nothreads_debug.zip templates/web_nothreads_release.zip -d "$templates"
