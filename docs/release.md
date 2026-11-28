# Vydávání

**Stav: kostra.** Vydávání přinese task 8 (#177); do té doby aplikace
žádné vydání nemá a tento dokument jen říká, co bude potřeba rozhodnout
a kde na to kód čeká. Postup sem doplní task 8.

Vydání — archiv, notarizaci, nahrání do App Store Connect a tagy — dělá
**jen člověk nebo CI**, nikdy Claude Code.

## Co platí už teď

- **Verze má každá platforma zvlášť**; tag nese prefix platformy:
  `apple-v<verze>`, například `apple-v1.0.0`
  (`shipard:docs/services.md` §11a).
- **Verze a číslo sestavení** jsou v `apple/Config/Version.xcconfig`
  (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`). Totéž ukazuje
  O aplikaci, `info.app` mostu a hlavička `X-Shipard-App-Version`.
- **Podpisové klíče, certifikáty a profily nejsou v repozitáři** — budou
  v GitHub environments. Team ID je jen v negitovaném
  `apple/Config/Local.xcconfig`.
- **Bundle ID `app.shipard.client` se nemění** — váže se na něj záznam
  v App Store Connect, položky Keychainu (klíče zařízení) a kontejner
  sandboxu.
- macOS: **App Sandbox a hardened runtime** jsou zapnuté od začátku
  (`apple/Shipard/Shipard.entitlements`, s Teamem
  `Shipard-Team.entitlements`; `Base.xcconfig`).
- **Release nemá ruční adresy ani výjimku ATS** — hlídá to `#if DEBUG`
  a samostatný `Info-Debug.plist`.

## Co přinese task 8

| Téma | Co je potřeba |
|---|---|
| Přepnutí hostingu | `apple/Shipard/Resources/hostings.json`: z testovacího `home.shpd.dev` / `shpd.dev` na `shipard.app` (#177 D37) |
| macOS mimo App Store | Developer ID, notarizace, sešití lístku, způsob aktualizací; kvůli `keychain-access-groups` (`Shipard-Team.entitlements`) i profil Developer ID |
| App Store a TestFlight | záznam v App Store Connect, popis oprávnění Místní síť, kontrola soukromí, nahrání sestavení |
| Číslo sestavení | automatické místo ručního v `Version.xcconfig` (#177 U50) |
| Ikona aplikace | `Assets.xcassets/AppIcon` je zatím prázdná |
| CI | podepsané sestavení a vydání z tagu `apple-v…`, klíče v GitHub environments |
| Zvednutí minima systémů | s novou hlavní verzí systému — aktuální a jedna předchozí (#177 D36) |
| App-Bound Domains | `WKAppBoundDomains` jako další pojistka originů — zvážit |

## Před každým vydáním

- `apple/scripts/test.sh` projde a `apple/.build/test-summary.txt` je
  z vydávaného commitu.
- Kontrakt: aplikace neimplementuje nic, co v
  `shipard:docs/native-bridge.md` není, a tabulka podpory v `README.md`
  odpovídá kódu.
- Release sestavení nemá v `Info.plist` klíč `NSAppTransportSecurity`
  a v Nastavení není oddíl Vývojový server.
