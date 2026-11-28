#!/usr/bin/env bash
#
# Mělký klon hlavního repa shipard/shipard (větev stable) jen ke čtení:
# kontrakt mostu docs/native-bridge.md, webová strana mostu a simulace
# (frontend/src/native/), server zařízení (modules/core/devices/),
# fixtures podpisu (tests/Fixtures/Devices/).
#
#   scripts/shipard-ref.sh     # založí nebo aktualizuje .cache/shipard/
#
# Klon je v .gitignore. V hlavním repu se tady nic nemění ani necommituje —
# změny hlavního repa jdou přes jeho vlastní checkout a tasky.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/.cache/shipard"
URL="https://github.com/shipard/shipard.git"

if [ -d "$DEST/.git" ]; then
    git -C "$DEST" fetch --quiet --depth 1 origin stable
    git -C "$DEST" checkout --quiet --detach FETCH_HEAD
else
    mkdir -p "$ROOT/.cache"
    git clone --quiet --depth 1 --branch stable "$URL" "$DEST"
fi

git -C "$DEST" log -1 --format='shipard stable: %h %cs %s'
