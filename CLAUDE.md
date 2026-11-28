# Shipard App — nativní aplikace Shipardu

Okno s WebView, ve kterém běží běžný Shipard, a k tomu device hub pro
periferie (účtenkové tiskárny, čtečky čárových kódů a RFID) a sdílená
pracoviště s PINem. Design issue
[#177](https://github.com/shipard/shipard/issues/177) v hlavním repu.

| Platforma | Adresář | Jazyk a UI | Stav |
|---|---|---|---|
| macOS, iPadOS, iOS | `apple/` | Swift 6, SwiftUI + `WKWebView`, minimum 26 | vzniká — `tasks/apple-phase1.md` |
| Windows, Android | — | — | mimo verzi 1 |

Komunikace, dokumentace a tasky česky; identifikátory v kódu anglicky —
stejně jako hlavní repo. Postup práce s Claudem (chat navrhuje a ověřuje,
Claude Code implementuje z tasků, člověk commituje a pushuje):
`shipard:docs/ai-workflow.md`.

## Vztah k `shpd` — kontrakt

**Zdroj pravdy je `shipard:docs/native-bridge.md`** (verze 1): most
`window.shipardNative`, metody, události, capabilities, chybové kódy,
tisková úloha, periferie a profily tiskáren, podepsaná volání zařízení.
Tady se kontrakt nekopíruje a nemění.

- **Přečti ho před každou prací na mostu nebo na voláních serveru.**
  Hlavní repo máš jako mělký klon jen ke čtení: `scripts/shipard-ref.sh`
  ho založí nebo aktualizuje v `.cache/shipard/` (negitované).
- **Rozpor mezi kontraktem a potřebou aplikace = zastav se a řekni to.**
  Kontrakt se mění v hlavním repu **před** implementací klienta
  (`shipard:docs/services.md` §12). Aplikace nesmí implementovat nic,
  co v kontraktu není.
- Webová strana mostu `shipard:frontend/src/native/` — výčty
  a validátory `contract.js`, simulace mostu `mock/` — je vzor chování
  proti serveru, ne kód k přenosu.
- Server: `shipard:modules/core/devices/` (registrace, podpis),
  `shipard:docs/prints.md` kap. 13–14 (ESC/POS, tiskové úlohy).
- Commity na obou stranách nesou stejné číslo issue (`#177`).

## Dokumentace

**Přečti PŘED implementací** to, co se týká tvé práce.

| Dokument | Co v něm je |
|---|---|
| `apple/CLAUDE.md` | konvence platformy Apple — **povinně před prací v `apple/`** |
| `docs/README.md` | index dokumentace |
| `docs/architecture.md` | vrstvy aplikace, tok volání mostu, originy, identita zařízení |
| `docs/development.md` | Xcode, Team a podepisování, `Local.xcconfig`, zařízení, testy |
| `docs/release.md` | podepisování, notarizace, aktualizace, App Store (task 8) |
| `docs/troubleshooting.md` | když něco nejede |
| `tasks/README.md` | index tasků a konvence |

Dokumenty v `docs/`, `apple/CLAUDE.md` a `testing/` vznikají v
`tasks/apple-phase1.md`.

## Architektura

```
apple/                  # macOS, iPadOS, iOS — viz apple/CLAUDE.md
testing/                # společné pro platformy: fixtures kontraktu,
                        #   falešná tiskárna, vzorové úlohy a bajty
docs/                   # dokumentace repa (česky)
tasks/                  # zadání pro Claude Code
scripts/
├── tasks-index.py      # kopie z hlavního repa — souhrn stavů tasků
└── shipard-ref.sh      # mělký klon hlavního repa do .cache/shipard/
```

Závislosti tečou jedním směrem: platforma → `testing/` (data) a kontrakt
v hlavním repu. Platformy mezi sebou kód nesdílí.

## Klíčové konvence

- **Logika je na serveru, aplikace přenáší** (kontrakt §1). ESC/POS se
  v aplikaci neskládá, šířky tiskáren nejsou v kódu.
- **Bezpečnost mostu**: most jen pro povolené originy a jen v hlavním
  rámci, původ se kontroluje u každého volání; PIN nikdy neprochází JS.
- **Veřejné repo.** Žádné reálné zdroje dat, firmy ani osoby, žádná ID
  zdrojů dat (jen syntetické `test-test-test-test`), Team ID, podpisové
  certifikáty, profily ani klíče. Nastavení stroje patří do negitovaného
  `CLAUDE.local.md` (vzor `CLAUDE.local.example.md`) a
  `apple/Config/Local.xcconfig`.
- **Proti serveru jen volný zdroj dat.** Automatické i ruční zkoušky
  proti serveru dělej jen na zdroji dat s třídou `free` vývojového serveru
  (`shipard:docs/ai-workflow.md` §7) — registrace zařízení i tiskové úlohy
  jsou zápisy do zdroje dat.
- **Fixtures**: zdrojem pravdy je repo, které fixture vyrábí; kopie nese
  pole `source` a mění se jen novou kopií.
- **Tasky** podle `tasks/README.md`; poslední krok implementace je
  hlavička `**Stav:**` a `python3 scripts/tasks-index.py` ve stejném
  commitu jako kód.
- **Commity** česky, s prefixem typu a oblasti jako v hlavním repu
  (`feat(bridge): …`, `docs(tasks): …`) a číslem issue (`#177`).
  **Push a PR jen na výslovný pokyn.**
- **Vydání** — archiv, notarizaci, nahrání do App Store Connect, tagy
  `apple-v…` — dělá jen člověk nebo CI, nikdy Claude Code.

## Příkazy pro vývoj

Build a testy platformy jsou v `apple/CLAUDE.md`.

```bash
scripts/shipard-ref.sh                  # mělký klon hlavního repa (kontrakt, vzory)
python3 scripts/tasks-index.py          # přegeneruje souhrn stavů tasků
python3 scripts/tasks-index.py --check  # jen ověří
```

## Otevřené úkoly

`tasks/README.md` — řada `apple-phase<N>` (#177 task 5a, 5b, 5c).
