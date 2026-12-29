#!/usr/bin/env bash
set -euo pipefail

mode="${1:-}"
purpose="${2:-}"
case "$purpose" in
    release) site=web ;;
    astera-verification) site=astera-browser-web ;;
    vsl-fixture) site=vsl-web ;;
    horizon-battle-layout) site=horizon-battle-web ;;
    *) echo "Unknown Web build purpose: $purpose" >&2; exit 2 ;;
esac

source_sha="$(git rev-parse HEAD)"
if [[ "$source_sha" != "${TARGET_SHA,,}" ]]; then
    echo "Web build checkout $source_sha does not match $TARGET_SHA" >&2
    exit 1
fi

files=(index.html index.js index.pck index.wasm)
if [[ "$purpose" != horizon-battle-layout ]]; then
    files+=(indexed_db.js indexed_db_vsl.js)
fi
for file in "${files[@]}"; do
    test -s "build/$site/$file"
done

snapshot() (
    printf 'commit %s\npurpose %s\n' "$source_sha" "$purpose"
    cd "build/$site"
    # Hash bytes on every platform and keep the same manifest format.
    find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum --binary |
        sed 's/^\([0-9a-f]\{64\}\) \*/\1  /'
)

manifest="build/$site.manifest"
case "$mode" in
    record) snapshot > "$manifest" ;;
    verify)
        actual="$(snapshot)"
        diff -u "$manifest" <(printf '%s\n' "$actual")
        ;;
    *) echo "Usage: $0 {record|verify} PURPOSE" >&2; exit 2 ;;
esac
cat "$manifest"
