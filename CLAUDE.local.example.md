# CLAUDE.local.md — osobní soubor stroje

Zkopíruj do `CLAUDE.local.md` (je v `.gitignore`) a vyplň. Claude Code ho
načte sám, Claude v chatu si ho přečte z připojené složky. Nic odsud
nepatří do commitů, issues ani tasků.

## Stroj

- Mac: <model>, macOS <verze>
- Xcode: <verze>
- Team pro podepisování: přihlášený v Xcode (Settings → Accounts); Team ID
  je jen v `apple/Config/Local.xcconfig`

## Hlavní repo

- mělký klon jen ke čtení: `.cache/shipard/` (`scripts/shipard-ref.sh`)
- vlastní checkout hlavního repa: <kde — např. vývojový server,
  `project_id` `shipard` v `remote-dev-bridge`>

## Vývojový server pro ruční ověření

- adresa: `http://<IP>/` (případně `https://<jméno>/`)
- volný zdroj dat (třída `free` podle `shpd-server ds-list`): `<ID>` —
  aplikace se ve vývoji připojuje **jen** k volnému zdroji dat

## Zařízení pro ruční ověření

- iPad: <model>, iPadOS <verze>
- iPhone: <model>, iOS <verze>

## Osobní workflow

- …
