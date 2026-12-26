#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
godot="${GODOT_BIN:-godot}"
mode="${1:-test}"

if [[ "$mode" != test && "$mode" != vsl-test && "$mode" != web && "$mode" != vsl-web && "$mode" != astera-web ]]; then
    echo "Usage: $0 [test|vsl-test|web|vsl-web|astera-web]" >&2
    exit 2
fi

version="$("$godot" --version)"
if [[ "$version" != 4.8.stable.official.6b1d9928d ]]; then
    echo "Expected Godot 4.8.stable.official.6b1d9928d, found $version" >&2
    exit 1
fi

mkdir -p -- "$root/build"
touch -- "$root/build/.gdignore"
if [[ "$mode" == test || "$mode" == web ]]; then
    "$godot" --headless --path "$root" --import 2>&1 | tee "$root/build/import.log"
    if grep -Eq '^(SCRIPT )?ERROR:' "$root/build/import.log"; then
        exit 1
    fi
fi

run_vsl() (
    local suite="$1" label="$2" profile log errors
    shift 2
    profile="$(mktemp -d "$root/build/vsl-test.XXXXXX")"
    export XDG_DATA_HOME="$profile" VSL_TEST_PROFILE="$profile"
    log="$root/build/tests-vsl-$label.log"
    "$godot" --headless --path "$vsl_project" --script "res://tests/vsl/$suite.gd" -- "$@" 2>&1 | tee "$log"
    errors="$(grep -E '^(SCRIPT )?ERROR:' "$log" || true)"
    case "$suite" in
        presentation/run)
            errors="$(printf '%s\n' "$errors" | grep -Ev "^ERROR: (res://build/vsl-presentation-corrupt-[0-9]+\.tres:[0-9]+ - Parse Error:|Failed loading resource: res://build/vsl-presentation-corrupt-[0-9]+\.tres\.$|Error loading resource: 'res://build/vsl-presentation-corrupt-[0-9]+\.tres'\.$)" || true)"
            ;;
        contracts/boot)
            errors="$(printf '%s\n' "$errors" | grep -vF 'ERROR: [invalid_launch_options] mode' || true)"
            ;;
    esac
    if [[ -n "$errors" ]]; then
        return 1
    fi
    case "$suite" in
        ui/common/run) grep -Fxq 'UI-IMP-01: 91 checks, 0 failures' "$log" ;;
        ui/start_save/run) grep -Eq '^UI-IMP-02: [1-9][0-9]* checks, 0 failures$' "$log" ;;
        ui/exploration/run) grep -Eq '^UI-IMP-03: [1-9][0-9]* checks, 0 failures$' "$log" ;;
        ui/battle/run) grep -Eq '^HORIZON BATTLE UI: [1-9][0-9]* passed, 0 failed, [1-9][0-9]* total$' "$log" ;;
        *) grep -Eq '^(VSL .*: [1-9][0-9]* passed, 0 failed(, [0-9]+ total)?|PASS: native boot [a-z0-9-]+)$' "$log" ;;
    esac
)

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
fi

if [[ "$mode" == test || "$mode" == vsl-test ]]; then
    vsl_project="$(mktemp -d "$root/build/vsl-native.XXXXXX")"
    "$godot" --headless --path "$root" --script res://tests/vsl/integration/stage_native.gd -- "$vsl_project"
    "$godot" --headless --path "$vsl_project" --import 2>&1 | tee "$root/build/tests-vsl-import.log"
    if grep -Eq '^(SCRIPT )?ERROR:' "$root/build/tests-vsl-import.log"; then
        exit 1
    fi
    run_vsl ui/common/run ui-common
    run_vsl ui/start_save/run ui-start-save
    run_vsl ui/exploration/run ui-exploration
    run_vsl ui/dialogue/run ui-dialogue
    run_vsl ui/battle/run ui-battle
    run_vsl contracts/run contracts
    run_vsl publisher/run publisher
    run_vsl events/run events
    run_vsl battle/run battle
    run_vsl battle/runner_contract battle-runner
    run_vsl presentation/run presentation
    run_vsl save/run save
    for variant in base random defeat fixed-defeat reinforcement input; do
        run_vsl contracts/launch_integration "launch-$variant" --variant="$variant"
    done
    run_vsl contracts/boot boot-vsl --probe=vsl --mode=vsl
    run_vsl contracts/boot boot-mixed --probe=invalid --mode=vsl --prototype=006
    run_vsl contracts/boot boot-duplicate --probe=invalid --mode=vsl --mode=vsl
    run_vsl contracts/boot boot-001-direct --probe=001-direct
    run_vsl contracts/boot boot-001 --probe=001 --prototype=001
    run_vsl contracts/boot boot-default --probe=default
    run_vsl contracts/boot boot-004 --probe=004 --prototype=004
    run_vsl contracts/boot boot-005 --probe=005 --prototype=005 --demo
    run_vsl contracts/boot boot-006 --probe=006 --prototype=006 --exploration-art --battle-fx
    run_vsl integration/native_isolation native-isolation
elif [[ "$mode" == vsl-web ]]; then
    "$godot" --headless --path "$root" --script res://tests/vsl/integration/build_web.gd
elif [[ "$mode" == astera-web ]]; then
    "$godot" --headless --path "$root" --script res://tests/vsl/integration/build_web.gd -- --astera
else
    mkdir -p -- "$root/build/web"
    "$godot" --headless --path "$root" --export-release Web "$root/build/web/index.html"
    cp -- "$root/assets/fonts/OFL-NotoSansJP.txt" "$root/build/web/"
    cp -- "$root/assets/save/indexed_db.js" "$root/assets/save/indexed_db_vsl.js" "$root/build/web/"
    for artifact in index.html index.js index.pck index.wasm indexed_db.js indexed_db_vsl.js; do
        test -s "$root/build/web/$artifact"
    done
fi
