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
#
# Podpis: když Config/Local.xcconfig nese DEVELOPMENT_TEAM, smí si xcodebuild
# u kroku 2 vyžádat certifikát a vývojový profil a zaregistrovat Mac v týmu
# (účet přihlášený v Xcode). Přeskočené testy Keychainu jsou pak chyba —
# podepsané sestavení Keychain mít musí. Bez Teamu (čistý klon) se staví
# ad-hoc a testy Keychainu se přeskočí.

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

# Team je jen v negitovaném Local.xcconfig; do souhrnu jde jen ano/ne, nikdy ID.
HAS_TEAM=0
if grep -Eq '^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*[A-Za-z0-9]' \
    "$APPLE_DIR/Config/Local.xcconfig" 2>/dev/null; then
    HAS_TEAM=1
fi

# -allowProvisioningUpdates: certifikát a profil; registraci Macu v týmu
# povoluje zvlášť -allowProvisioningDeviceRegistration (xcodebuild -help).
SIGNING_ARGS=()
if [ "$HAS_TEAM" -eq 1 ]; then
    SIGNING_ARGS=(-allowProvisioningUpdates -allowProvisioningDeviceRegistration)
fi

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

# Testy přeskočené sondou Keychainu — důvod přeskočení začíná „Keychain“
# (ShipardTests/KeychainIdentityStoreTests.swift).
skipped_keychain_names() {
    grep -E '➜ Test .* skipped: "Keychain' "$1" | sed -nE 's/.*➜ Test (.*) skipped: .*/\1/p' | sort -u
}

# run_step <popis> <soubor logu> <tests|hosted-tests|build> <příkaz…>
#   hosted-tests = testy hostované aplikací; s Teamem nesmí přeskočit Keychain.
run_step() {
    local label="$1" log="$2" kind="$3"
    shift 3

    echo "==> $label"
    "$@" >"$log" 2>&1
    local status=$?

    local detail=""
    if [ "$kind" = "tests" ] || [ "$kind" = "hosted-tests" ]; then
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

    local keychain_skipped=0
    if [ "$kind" = "hosted-tests" ] && [ "$HAS_TEAM" -eq 1 ]; then
        while IFS= read -r name; do
            [ -n "$name" ] || continue
            keychain_skipped=1
            FAILED_TESTS+=("$label: $name přeskočen, i když je nastavený Team — Keychain není dostupný (docs/troubleshooting.md)")
        done < <(skipped_keychain_names "$log")
    fi

    local result="OK"
    if [ "$keychain_skipped" -eq 1 ]; then
        result="CHYBA"
        FAILED=1
    fi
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

# ${pole[@]+…}: prázdné pole se set -u v bash 3.2 (macOS) jinak končí chybou.
run_step "xcodebuild test (macOS, ShipardTests)" "$LOG_DIR/xcodebuild-test-macos.log" hosted-tests \
    xcodebuild test \
        -project "$APPLE_DIR/Shipard.xcodeproj" \
        -scheme Shipard \
        -destination 'platform=macOS' \
        -derivedDataPath "$DERIVED_DATA" \
        ${SIGNING_ARGS[@]+"${SIGNING_ARGS[@]}"}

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

# Vývojový profil v sestavené aplikaci pro macOS — bez něj Keychain nefunguje.
SIGNING="bez Teamu (ad-hoc; testy Keychainu se přeskakují)"
if [ "$HAS_TEAM" -eq 1 ]; then
    PROFILE="ne"
    if [ -f "$DERIVED_DATA/Build/Products/Debug/Shipard.app/Contents/embedded.provisionprofile" ]; then
        PROFILE="ano"
    fi
    SIGNING="Team z Config/Local.xcconfig, vývojový profil v aplikaci: $PROFILE"
fi

{
    echo "Shipard — apple/scripts/test.sh"
    echo
    echo "Datum:   $(date '+%Y-%m-%d %H:%M:%S %z')"
    echo "Commit:  $COMMIT (větev $BRANCH, necommitované změny: $DIRTY)"
    echo "Xcode:   $(xcodebuild -version 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')"
    echo "Swift:   $(swift --version 2>/dev/null | sed -nE 's/.*(Apple Swift version [0-9.]+).*/\1/p' | head -1)"
    echo "Podpis:  $SIGNING"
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
