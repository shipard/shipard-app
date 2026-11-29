# Dokumentace Shipard App

Nativní aplikace Shipardu — okno s WebView a device hub pro periferie.
Kontrakt mezi webovou a nativní částí tady **není**: zdroj pravdy je
`shipard:docs/native-bridge.md` v hlavním repu (lokálně
`.cache/shipard/docs/native-bridge.md` po `scripts/shipard-ref.sh`).

| Dokument | Co v něm je | Kdy ho číst |
|---|---|---|
| [`architecture.md`](architecture.md) | vrstvy aplikace, tok volání mostu, originy, adresa zdroje dat, identita zařízení a podepsaná volání, kde co v kódu je | před prací na mostu, originech nebo zařízení |
| [`development.md`](development.md) | Xcode, Apple účet a Team, `Local.xcconfig`, zařízení a Režim pro vývojáře, hooky, testy, ruční adresa vývojového serveru | při nastavení stroje a před ručním ověřením |
| [`manual-testing.md`](manual-testing.md) | ruční ověření krok za krokem: spuštění na Macu v Xcode i z Terminálu, Web Inspector, hosting, vývojový server, Most a registrace, Release, iPad, iPhone a simulátor, tabulka výsledků | při ručním ověření tasku |
| [`release.md`](release.md) | podepisování, notarizace, aktualizace, App Store a TestFlight, tagy — kostra pro task 8 | před vydáním |
| [`troubleshooting.md`](troubleshooting.md) | když něco nejede: Místní síť, ATS, podpisový certifikát a profil, Keychain na macOS, Secure Enclave v simulátoru, chybějící most | když něco nejede |

Další místa:

- [`../CLAUDE.md`](../CLAUDE.md) — uspořádání repa, vztah ke kontraktu, konvence
- [`../apple/CLAUDE.md`](../apple/CLAUDE.md) — konvence platformy Apple
- [`../testing/README.md`](../testing/README.md) — co je společné pro platformy (fixtures)
- [`../tasks/README.md`](../tasks/README.md) — zadání a jejich stav

Dokumentace je česky, identifikátory v kódu anglicky. Popisuje, jak je to
udělané; když se s kódem rozejde, platí kód a dokument se opraví ve
stejném commitu jako změna.
