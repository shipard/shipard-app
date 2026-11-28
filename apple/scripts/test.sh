#!/usr/bin/env bash
#
# Testy platformy Apple jedním příkazem (#177 U49):
#
#   1. swift test             — logika v ShipardKit (bez simulátoru)
#   2. xcodebuild test        — most ve skutečném WKWebView (macOS, ShipardTests)
#   3. xcodebuild build       — sestavení pro iOS bez podpisu
#
#   apple/scripts/test.sh
#
# Souhrn — datum, commit, výsledek a počty každého kroku, názvy padlých
# testů — zapíše do apple/.build/test-summary.txt; odtud ho čte Claude
# v chatu. Úplné výstupy kroků jsou v apple/.build/test-logs/.
# Při chybě kteréhokoli kroku končí nenulovým kódem.

set -uo pipefail

APPLE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$APPLE_DIR/.." && pwd)"
BUILD_DIR="$APPLE_DIR/.build"
LOG_DIR="$BUILD_DIR/test-logs"
SUMMARY="$BUILD_DIR/test-summary.txt"
DERIVED_DATA="$BUILD_DIR/DerivedData"

mkdir -p "$LOG_DIR"

FAILED=0
STEP_LINES=()
FAILED_TESTS=()

# Počty z výstupu Swift Testing (stejný formát tiskne swift test i xcodebuild test).
#   ✔ Test run with 92 tests in 13 suites passed after 0.038 seconds.
#   ✘ Test "název" failed after 0.001 seconds with 1 issue.
#   ➜ Test "název" skipped: "důvod"
count_tests() {
    sed -nE 's/.*Test run with ([0-9]+) tests? in .*/\1/p' "$1" | tail -1
}

# Řádky padlých testů — bez závěrečného řádku „✘ Test run with … failed“.
failed_test_lines() {
    grep -E '✘ Test .* failed after ' "$1" | grep -vE '✘ Test run with ' || true
}

failed_test_names() {
    failed_test_lines "$1" | sed -nE 's/.*✘ Test (.*) failed after .*/\1/p' | sort -u
}

count_skipped() {
    grep -cE '➜ Test .* skipped' "$1" || true
}

# run_step <popis> <soubor logu> <tests|build> <příkaz…>
run_step() {
    local label="$1" log="$2" kind="$3"
    shift 3

    echo "==> $label"
    "$@" >"$log" 2>&1
    local status=$?

    local detail=""
    if [ "$kind" = "tests" ]; then
        local total failed skipped
        total="$(count_tests "$log")"
        failed="$(failed_test_names "$log" | grep -c . || true)"
        skipped="$(count_skipped "$log")"
        if [ -n "$total" ]; then
            detail="${total} testů, ${failed} selhalo"
            if [ "$skipped" != "0" ]; then
                detail="$detail, ${skipped} přeskočeno"
            fi
        else
            detail="testy neproběhly"
        fi
        while IFS= read -r name; do
            [ -n "$name" ] && FAILED_TESTS+=("$label: $name")
        done < <(failed_test_names "$log")
    fi

    local result="OK"
    if [ "$status" -ne 0 ]; then
        result="CHYBA"
        FAILED=1
        # Chyby překladu — ať je ze souhrnu vidět, proč krok nedoběhl.
        while IFS= read -r line; do
            [ -n "$line" ] && FAILED_TESTS+=("$label: $line")
        done < <(grep -E ': error: ' "$log" | sed -E "s#$REPO_ROOT/##" | sort -u | head -10)
    fi

    STEP_LINES+=("$(printf '%-44s %-6s %s' "$label" "$result" "$detail")")
    echo "    $result${detail:+ — $detail}"
}

run_step "swift test (ShipardKit)" "$LOG_DIR/swift-test.log" tests \
    swift test --package-path "$APPLE_DIR/ShipardKit"

run_step "xcodebuild test (macOS, ShipardTests)" "$LOG_DIR/xcodebuild-test-macos.log" tests \
    xcodebuild test \
        -project "$APPLE_DIR/Shipard.xcodeproj" \
        -scheme Shipard \
        -destination 'platform=macOS' \
        -derivedDataPath "$DERIVED_DATA"

run_step "xcodebuild build (iOS, bez podpisu)" "$LOG_DIR/xcodebuild-build-ios.log" build \
    xcodebuild build \
        -project "$APPLE_DIR/Shipard.xcodeproj" \
        -scheme Shipard \
        -configuration Release \
        -destination 'generic/platform=iOS' \
        -derivedDataPath "$DERIVED_DATA" \
        CODE_SIGNING_ALLOWED=NO

# --- souhrn -------------------------------------------------------------------

COMMIT="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo '?')"
BRANCH="$(git -C "$REPO_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"
DIRTY="ne"
if [ -n "$(git -C "$REPO_ROOT" status --porcelain 2>/dev/null)" ]; then
    DIRTY="ano"
fi

{
    echo "Shipard — apple/scripts/test.sh"
    echo
    echo "Datum:   $(date '+%Y-%m-%d %H:%M:%S %z')"
    echo "Commit:  $COMMIT (větev $BRANCH, necommitované změny: $DIRTY)"
    echo "Xcode:   $(xcodebuild -version 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')"
    echo "Swift:   $(swift --version 2>/dev/null | sed -nE 's/.*(Apple Swift version [0-9.]+).*/\1/p' | head -1)"
    echo
    for line in "${STEP_LINES[@]}"; do
        echo "$line"
    done
    echo
    echo "Padlé testy a chyby:"
    if [ "${#FAILED_TESTS[@]}" -eq 0 ]; then
        echo "  (žádné)"
    else
        for name in "${FAILED_TESTS[@]}"; do
            echo "  $name"
        done
    fi
    echo
    if [ "$FAILED" -eq 0 ]; then
        echo "Výsledek: OK"
    else
        echo "Výsledek: CHYBA — úplné výstupy v apple/.build/test-logs/"
    fi
} >"$SUMMARY"

echo
cat "$SUMMARY"

exit "$FAILED"
