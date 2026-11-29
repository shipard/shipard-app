# Vývoj

Jak si nastavit stroj, sestavit aplikaci, pustit testy a ručně ji
vyzkoušet proti vývojovému serveru. Konvence kódu jsou v
[`../apple/CLAUDE.md`](../apple/CLAUDE.md).

## 1. Co je potřeba

- Mac s aktuálním **Xcode** (SDK 26 nebo novější; minimum aplikace je
  macOS, iPadOS a iOS 26).
- **Python 3** — hooky a `scripts/tasks-index.py`.
- Pro podepsaný build a zkoušky na zařízení **Apple účet v Xcode**
  (Xcode → Settings → Accounts), jeho Team a certifikát
  **Apple Development** (níže → S Teamem).

Po klonu:

```bash
scripts/shipard-ref.sh                 # mělký klon hlavního repa do .cache/shipard/ (kontrakt, vzory)
git config core.hooksPath .githooks    # zapne pre-commit
```

Pre-commit ověřuje citlivé údaje ve staged souborech
(`scripts/check-sensitive.py`) a index tasků. Repo je veřejné: názvy
firem, skutečná ID zdrojů dat, Team ID a adresy vlastních serverů si
zapiš do negitovaného `.git/sensitive-terms` (jeden termín na řádek) —
hook pak commit s nimi zastaví.

Nastavení stroje (verze, zařízení, adresa vývojového serveru, volný zdroj
dat) patří do negitovaného `CLAUDE.local.md` — vzor
`CLAUDE.local.example.md`.

## 2. Sestavení

Projekt `apple/Shipard.xcodeproj`, schéma **Shipard**, jeden cíl pro Mac,
iPad a iPhone.

### Bez Teamu

Čistý klon se sestaví hned:

- **macOS** — ad-hoc podpis („Sign to Run Locally“). Aplikace běží, most
  funguje, ale **Keychain ne**: `device.register` vrátí `INTERNAL_ERROR`
  (`troubleshooting.md`).
- **Simulátor iOS** — funguje celý, klíč je softwarový
  (`keyStorage: keychain`).

```bash
xcodebuild -project apple/Shipard.xcodeproj -scheme Shipard -destination 'platform=macOS' build
xcodebuild -project apple/Shipard.xcodeproj -scheme Shipard -destination 'generic/platform=iOS Simulator' build
```

### S Teamem

Registraci zařízení na Macu a cokoli na skutečném iPadu a iPhonu potřebuje
podpis Teamem:

```bash
cp apple/Config/Local.example.xcconfig apple/Config/Local.xcconfig
# do Local.xcconfig doplň:  DEVELOPMENT_TEAM = <Team ID>
```

`Local.xcconfig` je v `.gitignore` — Team ID do gitu nepatří.

**Certifikát Apple Development.** Vývojové sestavení se podepisuje
certifikátem Apple Development: Xcode → Settings → Accounts → Manage
Certificates → „+“ → Apple Development. **Developer ID na vývoj nestačí**
— je pro distribuci mimo App Store a vývojový profil se k němu neváže.

Potom v Xcode Run, nebo:

```bash
xcodebuild -project apple/Shipard.xcodeproj -scheme Shipard -destination 'platform=macOS' -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
```

První podepsané sestavení si s účtem přihlášeným v Xcode vyžádá vývojový
profil a **zaregistruje Mac v týmu**: `-allowProvisioningUpdates` smí
založit certifikát a profil, registraci zařízení povoluje zvlášť
`-allowProvisioningDeviceRegistration`. Profil pak zůstává na stroji
a další sestavení přepínače nepotřebují. `apple/scripts/test.sh` je předává
sám, když `Local.xcconfig` nese Team.

**Keychain na macOS.** Keychain chráněný daty se váže na identifikátor
aplikace a ten na macOS přichází jen z vývojového profilu — podpis
certifikátem sám nestačí. Sestavení s Teamem proto používá
`Shipard/Shipard-Team.entitlements` s `keychain-access-groups`; kvůli němu
automatické podepisování profil přibalí. Bez Teamu zůstává
`Shipard/Shipard.entitlements` jen se sandboxem — omezené entitlement bez
profilu by systém při spuštění ad-hoc sestavení ukončil. Výběr je
v `Base.xcconfig` podle `DEVELOPMENT_TEAM`. Kontrola sestavené aplikace:

```bash
codesign -d --entitlements - <cesta>/Shipard.app   # application-identifier a keychain-access-groups
ls <cesta>/Shipard.app/Contents/embedded.provisionprofile
```

### Zařízení

iPad a iPhone: připojit, na zařízení zapnout **Režim pro vývojáře**
(Nastavení → Soukromí a zabezpečení → Režim pro vývojáře) a důvěřovat
počítači. V Xcode vybrat zařízení jako cíl a Run; při prvním spuštění na
zařízení potvrdit vývojáře (Nastavení → Obecné → VPN a správa zařízení).

### Nastavení sestavení

Všechno je v `apple/Config/*.xcconfig`, v projektu nic:

| Soubor | Co nese |
|---|---|
| `Base.xcconfig` | bundle ID, platformy a minima, Swift, klíče Info.plist, sandbox, podpis a výběr entitlements podle Teamu |
| `Debug.xcconfig` | vývojové sestavení — `Info-Debug.plist` s výjimkou ATS |
| `Release.xcconfig` | vydané sestavení — `Info.plist` bez výjimek |
| `Tests.xcconfig` | co se liší u cíle `ShipardTests` |
| `Version.xcconfig` | verze a číslo sestavení |
| `Local.xcconfig` | Team ID (negitovaný) |

## 3. Testy

```bash
apple/scripts/test.sh
```

Pustí `swift test` (logika v `ShipardKit`), `xcodebuild test` na macOS
(most ve skutečném `WKWebView`) a build pro iOS bez podpisu. Souhrn —
datum, commit, výsledek a počty každého kroku, názvy padlých testů —
zapíše do `apple/.build/test-summary.txt`; úplné výstupy jsou
v `apple/.build/test-logs/`. Při chybě končí nenulovým kódem. Řádek
`Podpis:` v souhrnu říká, jestli se stavělo s Teamem a jestli má aplikace
vývojový profil — Team ID v souhrnu není.

Jednotlivě:

```bash
swift test --package-path apple/ShipardKit
swift test --package-path apple/ShipardKit --filter BridgeDispatcherTests
xcodebuild -project apple/Shipard.xcodeproj -scheme Shipard -destination 'platform=macOS' test
xcodebuild -project apple/Shipard.xcodeproj -scheme Shipard -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Testy `KeychainIdentityStore` běží v simulátoru a v sestavení podepsaném
Teamem; v ad-hoc sestavení pro macOS se přeskočí (souhrn je uvádí jako
přeskočené). Když `Local.xcconfig` nese Team, je přeskočení **chyba** —
souhrn testy vyjmenuje a `test.sh` skončí nenulově
(`troubleshooting.md` → Testy Keychainu se přeskakují).

CI (`.github/workflows/apple.yml`) pouští `swift test` a build pro macOS
a iOS bez podpisu při změně `apple/`, `testing/` nebo workflow.

## 4. Ruční ověření proti vývojovému serveru

Podrobný postup krok za krokem — spuštění v Xcode, Web Inspector, hosting,
Release, iPad a iPhone a tabulka výsledků — je v
[`manual-testing.md`](manual-testing.md). Tady jen shrnutí.

**Jen na volném zdroji dat** (třída `free` podle `shpd-server ds-list`
na vývojovém serveru). Registrace zařízení je zápis do zdroje dat.

1. Spusť **vývojové sestavení** (Debug).
2. Nastavení (macOS ⌘, · iPad a iPhone tlačítko „…“ nad stránkou) →
   **Vývojový server** → přidej adresu, například
   `http://10.0.0.5/test-test-test-test/app/`, a **Otevřít**.
   - `https` jde kamkoli, `http` jen na privátní adresu IPv4 a `localhost`.
   - Self-signed https se neřeší — stačí `http://<IP>/<ID>/app/`; podpis
     je nativní a zabezpečený kontext nepotřebuje.
   - Systém se zeptá na oprávnění **Místní síť** — povol.
3. Přihlas se jako administrátor zdroje dat.
4. Stránka **Most** ve vývojářském dashboardu (`http://<IP>/_dev/`) má
   ukázat skutečný most, ne simulaci. Mimo zdroj dat je `dataSource`
   `null` a `capabilities` prázdné — to je správně.
5. Ve zdroji dat: Nastavení → Zařízení → **Toto zařízení** →
   Registrovat → Synchronizovat. Záznam má platformu (`macos`, `ipados`,
   `ios`), `keyStorage` (`secureEnclave`, v simulátoru `keychain`) a verzi
   aplikace.
6. Zneplatnit → další synchronizace vrátí `DEVICE_REVOKED` a identita
   zmizí z přehledu **Identity zařízení** v Nastavení aplikace. Nová
   registrace = nové `deviceId`.

Přehled Identity zařízení (jen Debug) ukazuje pro každý zdroj dat adresu,
`deviceId`, uložení klíče a režim — nikdy klíče.

Platforma `ios` na serveru: iPhone se zaregistruje až po
`shipard:tasks/native-app-prep.md` (server a webová strana hodnotu `ios`
do té doby neznají).

## 5. Ladění

- **Web Inspector**: ve vývojovém sestavení je WebView inspektovatelný —
  Safari → Develop → název zařízení → stránka.
- **Log aplikace**: subsystém `app.shipard.client`, kategorie `bridge`
  (odmítnutá volání mostu) a `device` (identita, synchronizace).

  ```bash
  log stream --predicate 'subsystem == "app.shipard.client"' --level info
  ```

- **Stav aplikace**: nastavení (`personalProfileID`, `lastVisitedURL`,
  ruční adresy) v `UserDefaults`; na macOS v kontejneru
  `~/Library/Containers/app.shipard.client/`. Smazání kontejneru vrátí
  aplikaci do stavu po instalaci — identity v Keychainu ale zůstanou.

## 6. Fixture podpisu

`testing/fixtures/devices/` — popis v tamním `README.md`. Novou fixture
z CryptoKitu vyrobí `swift run make-device-fixture`
(v `apple/ShipardKit`); dělá se jen s důvodem, kopie v hlavním repu by se
s ní rozešla.
