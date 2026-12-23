#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
godot="${GODOT_BIN:-godot}"
mode="${1:-test}"

if [[ "$mode" != test && "$mode" != web ]]; then
    echo "Usage: $0 [test|web]" >&2
    exit 2
fi

version="$("$godot" --version)"
if [[ "$version" != 4.8.stable.official.6b1d9928d ]]; then
    echo "Expected Godot 4.8.stable.official.6b1d9928d, found $version" >&2
    exit 1
fi

mkdir -p -- "$root/build"
touch -- "$root/build/.gdignore"
"$godot" --headless --path "$root" --import 2>&1 | tee "$root/build/import.log"
if grep -Eq '^(SCRIPT )?ERROR:' "$root/build/import.log"; then
    exit 1
fi

if [[ "$mode" == test ]]; then
    suites=(
        tests/run.gd
        tests/battle/domain/run.gd
        tests/battle/ui/run.gd
        tests/lynx/domain/run.gd
        tests/battle/lynx_domain/run.gd
        tests/lynx/ui/run.gd
        tests/lynx/integration/run.gd
        tests/equipment/domain/run.gd
        tests/equipment/ui/run.gd
        tests/equipment/integration/run.gd
        tests/save/spike/run.gd
        tests/save/runtime/run.gd
        tests/story/run.gd
        tests/story/integration/run.gd
        tests/design/run.gd
    )
    for suite in "${suites[@]}"; do
        log="$root/build/${suite//\//-}.log"
        "$godot" --headless --path "$root" --script "res://$suite" 2>&1 | tee "$log"
        if grep -Eq '^(SCRIPT )?ERROR:' "$log"; then
            exit 1
        fi
    done
else
    mkdir -p -- "$root/build/web"
    "$godot" --headless --path "$root" --export-release Web "$root/build/web/index.html"
    cp -- "$root/assets/fonts/OFL-NotoSansJP.txt" "$root/build/web/"
    cp -- "$root/assets/save/indexed_db.js" "$root/build/web/"
    for artifact in index.html index.js index.pck index.wasm indexed_db.js; do
        test -s "$root/build/web/$artifact"
    done
fi
