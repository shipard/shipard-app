# Apple — Keychain v podepsaném sestavení pro macOS (#177 task 5a, oprava)

**Stav:** částečně — implementováno 2026-11-28 (2 commity; příčina −34018 potvrzená, `apple/scripts/test.sh` s Teamem 22 testů bez přeskočených); zbývá běh CI po pushi

> Task pro Claude Code (2 commity). Navazuje na `tasks/apple-phase1.md`.
> Na macOS se v sestavení podepsaném Teamem testy Keychainu pořád
> přeskakují a aplikace by identitu zařízení neuložila — `device.register`
> by vrátil `INTERNAL_ERROR`. iOS a iPadOS na zařízení se to netýká
> (sestavení pro zařízení má vývojový profil vždy).

## Zjištění

- Souhrn `apple/scripts/test.sh` z 2026-11-28 17:37 (podepsáno certifikátem
  Apple Development): `xcodebuild test` 22 testů, 3 přeskočené — sada
  „Identity v Keychainu“, protože `KeychainProbe` položku neuloží.
- V logu podpisu chybí vývojový profil (žádný řádek `Provisioning Profile:`)
  a entitlements nesou jen sandbox, síť, soubory a `get-task-allow` — bez
  `com.apple.application-identifier` a `keychain-access-groups`. Keychain
  chráněný daty (`kSecUseDataProtectionKeychain`) na macOS bez
  identifikátoru aplikace z profilu zápis odmítne; očekávaná chyba je
  `errSecMissingEntitlement` (−34018).
- `apple/scripts/test.sh` volá `xcodebuild test` bez
  `-allowProvisioningUpdates`, takže si z příkazové řádky neumí vyžádat
  certifikát, profil ani registraci Macu v týmu.

## Co je potřeba udělat

1. **Ověř příčinu.** Dočasně si vypiš `OSStatus` ze `SecItemAdd` v sondě
   nebo v testu a potvrď −34018. Jiný kód = zastav se a řekni to.
2. **Entitlements jen se Teamem.** Sestavení pro macOS s `DEVELOPMENT_TEAM`
   dostane `keychain-access-groups` = `$(AppIdentifierPrefix)app.shipard.client`,
   aby automatické podepisování vytvořilo vývojový profil s identifikátorem
   aplikace. Omezené entitlement bez profilu by systém při spuštění
   ad-hoc sestavení ukončil, proto ho nese jen sestavení s Teamem: dva
   soubory entitlements a výběr v `Config/Base.xcconfig` stejným vzorem jako
   `CODE_SIGN_IDENTITY`. Bez Teamu (CI, čistý klon) zůstává dnešní stav
   včetně přeskočení testů Keychainu. `KeychainIdentityStore` se nemění —
   výchozí přístupová skupina je první ze seznamu.
3. **`apple/scripts/test.sh`.** K `xcodebuild test` přidej
   `-allowProvisioningUpdates` (s účtem přihlášeným v Xcode si vytvoří
   certifikát a profil a zaregistruje Mac). Když `Config/Local.xcconfig`
   nese `DEVELOPMENT_TEAM`, jsou přeskočené testy Keychainu **chyba** —
   souhrn to řekne a skript skončí nenulově.
4. **Dokumentace.**
   - `docs/development.md` — certifikát Apple Development (Xcode →
     Settings → Accounts → Manage Certificates → „+“ → Apple Development;
     Developer ID na vývoj nestačí), první podepsané sestavení zaregistruje
     Mac v týmu.
   - `docs/troubleshooting.md` — hesla „No signing certificate … found“
     a „Testy Keychainu se přeskakují / `device.register` na Macu vrací
     `INTERNAL_ERROR`“.
   - `apple/CLAUDE.md` — pravidlo: omezená entitlements jen v sestavení
     s Teamem.

## Commity

1. `fix(apple): Keychain v podepsaném sestavení pro macOS (#177 D39, U49)` — ověření příčiny (kód v popisu commitu), entitlements, xcconfig, `scripts/test.sh`
2. `docs: podepisování ve vývoji a Keychain na macOS (#177)` — bod 4, **Stav**, `python3 scripts/tasks-index.py`

## Hotovo když

- [x] příčina potvrzená, `OSStatus` je v popisu prvního commitu
- [x] `apple/scripts/test.sh` s Teamem: `xcodebuild test` bez přeskočených
      testů Keychainu; log podpisu ukazuje vývojový profil
- [x] bez Teamu (`xcodebuild … DEVELOPMENT_TEAM=` z příkazové řádky):
      sestavení i testy projdou, testy Keychainu se přeskočí
- [ ] workflow CI (bez podpisu) beze změny výsledku — oba příkazy
      z workflow lokálně projdou (bez Teamu, `CODE_SIGNING_ALLOWED=NO`);
      běh ověří až push
- [x] dokumentace podle bodu 4, hlavička **Stav** a index tasků aktualizované

## Výsledek (2026-11-28)

- **Příčina:** `SecItemAdd` i `SecItemUpdate` v sestavení podepsaném
  certifikátem bez profilu vrací −34018 (`errSecMissingEntitlement`).
- **Po opravě:** sestavení s Teamem nese `Shipard-Team.entitlements`,
  přibalený profil („Mac Team Provisioning Profile: *“ — zástupný, App ID
  v účtu nevzniká) a v podpisu `application-identifier`
  a `keychain-access-groups`; 22 testů, žádný přeskočený.
- **Jinak než v zadání:**
  - registraci Macu z příkazové řádky povoluje až
    `-allowProvisioningDeviceRegistration` (`xcodebuild -help`), ne samotné
    `-allowProvisioningUpdates` — `test.sh` předává oba;
  - `test.sh` je předává jen s Teamem, cesta bez Teamu je beze změny;
  - souhrn má navíc řádek `Podpis:` (Team ano/ne, profil v aplikaci
    ano/ne — bez Team ID);
  - nad rámec bodu 4 jsou jednořádkové opravy v `docs/README.md`,
    `docs/architecture.md` a `docs/release.md` (task 8: sestavení
    Developer ID bude kvůli `keychain-access-groups` potřebovat profil).
