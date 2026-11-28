# Shipard App

Nativní aplikace [Shipardu](https://github.com/shipard/shipard) — okno,
ve kterém běží běžný Shipard, a k tomu tisk na účtenkové tiskárny,
čtečky čárových kódů a RFID a sdílená pracoviště s PINem. Shipard
v prohlížeči funguje dál; aplikace přidává to, co prohlížeč neumí.

| Platforma | Adresář | Stav |
|---|---|---|
| macOS, iPadOS, iOS | `apple/` | ve vývoji |
| Windows, Android | — | později |

## Podpora mostu podle platforem

Kontrakt je jeden —
[`docs/native-bridge.md`](https://github.com/shipard/shipard/blob/stable/docs/native-bridge.md)
v hlavním repu (verze 1). Pokrytí se liší podle platformy a verze
aplikace; webová aplikace se řídí seznamem `capabilities` z metody `info`,
ne touto tabulkou.

| Metoda / událost | Capability | Apple |
|---|---|---|
| `info` | — | plánováno (5a) |
| `device.register`, `device.sync` | `device` | plánováno (5a) |
| `device.enroll` | `device` | plánováno (task 6) |
| `peripherals.list`, `shipard:peripheral` | `peripherals` | plánováno (5b) |
| `print.submit` — `escpos` | `print.escpos` | plánováno (5b) |
| `print.submit` — `pdf` | `print.pdf` | — |
| `shipard:scan` | `scanner` | plánováno (5c) |
| `session.lock`, `session.take`, `shipard:session` | `profiles` | plánováno (task 6) |
| `auth.external` | `auth.external` | plánováno (task 7) |

## Pro vývojáře

- [`CLAUDE.md`](CLAUDE.md) — uspořádání repa, vztah ke kontraktu, konvence
- [`docs/`](docs/) — architektura, vývoj, vydávání, troubleshooting
- [`tasks/`](tasks/README.md) — zadání a jejich stav

Licence MIT — viz [`LICENSE`](LICENSE).
