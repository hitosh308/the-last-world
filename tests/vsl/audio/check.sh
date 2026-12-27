#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.."
godot="${GODOT_BIN:-godot}"
mkdir -p build
touch build/.gdignore
probe="$(mktemp -d "$PWD/build/vsl-audio.XXXXXX")"
export XDG_DATA_HOME="$probe/profile"
ffmpeg -nostdin -v error -f lavfi -i anullsrc=r=48000:cl=mono -t 1 \
    -c:a libvorbis "$probe/silence.ogg"
"$godot" --headless --path . --script res://tests/vsl/audio/run.gd -- "$probe/silence.ogg" \
    2>&1 | tee "$probe/native.log"
if rg -q '^(SCRIPT )?ERROR:|^WARNING:' "$probe/native.log"; then exit 1; fi
rg -q '^VSL Audio: [1-9][0-9]* checks, 0 failures$' "$probe/native.log"
