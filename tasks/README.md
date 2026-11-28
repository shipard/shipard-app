# Tasks — pracovní zadání pro Claude Code

Zadání (PRD) pro implementaci v tomto repu. Každý soubor je samostatný
úkol pro jednu Claude Code session. Konvence jsou stejné jako v hlavním
repu — `shipard:tasks/README.md` → Konvence (hlavička se stavem,
pojmenování, struktura PRD, citlivé údaje, otevřené otázky). Tady je jen
to, co je jinak nebo navíc.

Tasky se po dokončení **nemažou** — jsou historickým záznamem designu
a rozhodnutí. Když se task a kód rozejdou, věř kódu.

---

<!-- STAV:BEGIN — generováno scripts/tasks-index.py, needituj ručně -->

## Stav

Celkem 2 tasků: **částečně** 2.

Zdroj pravdy je řádek `**Stav:**` v hlavičce každého tasku; tato
tabulka je generovaná (`scripts/tasks-index.py`). Hotové tasky se
nevypisují — níže je jen to, co není dokončené.

| Task | Stav | Poznámka |
|------|------|----------|
| `apple-keychain-signing.md` | částečně | implementováno 2026-11-28 (2 commity; příčina −34018 potvrzená, `apple/scripts/test.sh` s Teamem 22 testů bez přeskočených); zbývá běh CI po pushi |
| `apple-phase1.md` | částečně | implementováno 2026-11-28 (6 commitů, `apple/scripts/test.sh` prochází); zbývá ruční ověření člověkem na Macu, iPadu a iPhonu (Hotovo když) a první běh CI po pushi |

<!-- STAV:END -->

## Apple — macOS, iPadOS, iOS (#177 task 5)

Aplikace pro platformy Apple v `apple/`. Design issue
[#177](https://github.com/shipard/shipard/issues/177) v hlavním repu,
kontrakt `shipard:docs/native-bridge.md`.

| Task | Č. | Co řeší |
|------|----|---------|
| `apple-phase1.md` | 5a | Kostra repa a aplikace: projekt a balíček `ShipardKit`, okno s `WKWebView` na portálu hostingu, navigace a stahování, most `window.shipardNative` s `info`, identita pro každý zdroj dat v Secure Enclave, `device.register` a `device.sync` s podepsanými voláními, fixtures podpisu WebCrypto ↔ CryptoKit, O aplikaci, testy a CI (#177 D34–D41, U44–U52) |
| `apple-keychain-signing.md` | 5a | Oprava po ověření 5a: Keychain v podepsaném sestavení pro macOS (entitlements a vývojový profil jen se Teamem, `-allowProvisioningUpdates` v `scripts/test.sh`, přeskočené testy Keychainu se Teamem jako chyba, dokumentace podepisování ve vývoji) (#177 D39, U49) |

## Konvence navíc

- **Pojmenování**: řady podle platformy `<platforma>-phase<N>.md`
  (`apple-phase1.md`), jednorázové úkoly kebab-case s prefixem platformy
  (`apple-…`); co platí pro všechny platformy, je bez prefixu.
- **Číslování rozhodnutí** (`D`, `U`) pokračuje v design issue hlavního
  repa (#177) — v tomto repu se nezakládá znovu.
- **Odkazy do hlavního repa** prefixem `shipard:cesta`
  (`shipard:docs/native-bridge.md`); lokálně v `.cache/shipard/`
  (`scripts/shipard-ref.sh`).

## Mapa projektů

| `project_id` | Repo | Role |
|---|---|---|
| `shipard_app` | `shipard/shipard-app` | tento repozitář — nativní aplikace |
| `shipard` | `shipard/shipard` | hlavní aplikace, kontrakt mostu, server zařízení a tisků |
