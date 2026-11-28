# Platforma Apple — konvence

Aplikace Shipard pro macOS, iPadOS a iOS. Kořenový `CLAUDE.md` platí celý
(kontrakt, veřejné repo, jen volný zdroj dat, commity); tady je jen to, co
je specifické pro `apple/`. Jak to celé drží pohromadě, popisuje
`docs/architecture.md`.

## Struktura

```
apple/
├── Shipard.xcodeproj        # cíle Shipard a ShipardTests; složky synchronizované
├── Shipard/                 # cíl aplikace — tenký
│   ├── App/                 #   @main, scéna oken, příkazy menu, AppModel
│   ├── Web/                 #   WKWebView, delegáti, handler zpráv mostu
│   ├── Screens/             #   Nastavení, chyba načtení, tlačítko nabídky
│   ├── Resources/           #   hostings.json, Assets, Info.plist, Info-Debug.plist
│   ├── Shipard.entitlements #   macOS bez Teamu (ad-hoc): sandbox
│   └── Shipard-Team.entitlements #  macOS s Teamem: sandbox + keychain-access-groups
├── ShipardTests/            # xcodebuild test — most ve skutečném WKWebView, Keychain
├── ShipardKit/              # Swift package — veškerá logika
│   ├── Sources/ShipardKit/  #   App/, Origins/, Bridge/, Device/, Server/, Resources/bridge.js
│   ├── Sources/make-device-fixture/
│   └── Tests/ShipardKitTests/
├── Config/                  # Base, Debug, Release, Tests, Version, Local.example (.xcconfig)
└── scripts/test.sh
```

## Pravidla

- **Logika patří do `ShipardKit`, cíl aplikace je tenký.** Originy, most,
  identita zařízení, podpis a volání serveru jsou v balíčku a testují se
  `swift test` bez simulátoru. V cíli aplikace zůstávají okna, `WKWebView`
  s delegáty a nativní obrazovky — delegát se zeptá `ShipardKit` a rozhodnutí
  jen provede. `ShipardKit` nezávisí na WebKitu, SwiftUI, AppKitu ani UIKitu.
- **Swift 6 s úplnou kontrolou souběžnosti.** Cíl aplikace je `@MainActor`
  (výslovně, bez výchozí izolace), služba zařízení je `actor`. Žádné
  `@unchecked Sendable` ani `nonisolated(unsafe)` bez komentáře proč.
- **Projekt se ručně mění jen kvůli cílům.** Složky `Shipard/`,
  `ShipardTests/` a `Config/` jsou synchronizované — nový soubor stačí
  uložit na disk. Výjimky z členství v cíli (`Info.plist`,
  `Info-Debug.plist`, `Shipard.entitlements`, `Shipard-Team.entitlements`)
  jsou v `project.pbxproj`.
- **Nastavení sestavení jen v xcconfig**, ne v projektu. `Base.xcconfig`
  je společný, `Debug.xcconfig` a `Release.xcconfig` ho vkládají,
  `Tests.xcconfig` přepisuje, co se liší u testů. Team ID jen v negitovaném
  `Config/Local.xcconfig`.
- **Omezená entitlements jen v sestavení s Teamem.** Entitlement, které
  musí povolit vývojový profil (`keychain-access-groups` a každé další
  takové), patří jen do `Shipard-Team.entitlements` — bez profilu by
  systém ad-hoc sestavení při spuštění ukončil. Co profil nepotřebuje
  (sandbox, síť, soubory), se píše do **obou** souborů. Výběr souboru je
  v `Base.xcconfig` podle `DEVELOPMENT_TEAM`; bez Teamu (CI, čistý klon)
  se nic z toho neuplatní.
- **Bundle ID `app.shipard.client` se nemění** — váže se na něj App Store
  Connect, položky Keychainu (klíče zařízení) a kontejner sandboxu.
- **Verze a číslo sestavení** jsou v `Config/Version.xcconfig`; čte je
  `AppVersion` a z ní O aplikaci, `info.app` i hlavička
  `X-Shipard-App-Version`. Nikde jinde se verze nepíše.
- **Vývojové věci jen v Debug.** Ruční adresy vývojového serveru a přehled
  identit jsou pod `#if DEBUG`, výjimka ATS jen v `Info-Debug.plist`.
  Release ruční adresy nemá a `OriginPolicy` je nedostane.
- **Žádné závislosti třetích stran** bez rozhodnutí v #177. Bez XcodeGen
  a Tuistu.
- **Kontrakt se čte, ne opisuje.** Výčty kontraktu jsou na jednom místě
  (`Bridge/BridgeContract.swift`), podepisovaný řetězec skládá jen
  `DeviceSigner`. Metoda, pole nebo hodnota, která v
  `shipard:docs/native-bridge.md` není, do aplikace nepatří.
- **Texty rozhraní** jsou česky ve zdroji; do JS a serveru jdou jen kódy
  a anglické `message` pro vývojáře (kontrakt §2.3).
- **Minimum systémů** (macOS, iPadOS a iOS 26) je aktuální hlavní verze
  a jedna předchozí; zvedá se s vydáním nové hlavní verze (#177 D36).

## Testy

- **Každé pravidlo má test v `ShipardKit`** — dispečer mostu, originy,
  adresa zdroje dat, podpis, fixtures a podepsaná volání proti falešnému
  serveru (`FakeDeviceServer` přes `URLProtocol`; ověřuje podpis
  i jednorázové výzvy).
- **`ShipardTests`** jsou hostované aplikací: obálka `bridge.js`, handler
  zpráv a nativní kontrola původu ve skutečném `WKWebView` (stránky
  z řetězce, bez sítě) a `KeychainIdentityStore`. Keychain funguje
  v simulátoru a v sestavení podepsaném Teamem (vývojový profil); v ad-hoc
  sestavení pro macOS se jeho testy přeskočí. S Teamem je přeskočení
  chyba — `scripts/test.sh` skončí nenulově.
- Testy nesahají na síť, na Keychain aplikace ani na její nastavení —
  `AppModel` dostane vlastní `UserDefaults`, dočasné úložiště WebView
  a službu zařízení s identitami v paměti.
- Proti skutečnému serveru se zkouší jen ručně a jen na volném zdroji dat.

## Příkazy

```bash
apple/scripts/test.sh                       # vše: swift test, xcodebuild test (macOS), build iOS
cat apple/.build/test-summary.txt           # souhrn posledního běhu

swift test --package-path apple/ShipardKit  # jen logika
swift test --package-path apple/ShipardKit --filter DeviceServiceTests

# sestavení bez Teamu (ad-hoc na macOS, simulátor iOS)
xcodebuild -project apple/Shipard.xcodeproj -scheme Shipard -destination 'platform=macOS' build
xcodebuild -project apple/Shipard.xcodeproj -scheme Shipard -destination 'generic/platform=iOS Simulator' build

# hostované testy v simulátoru (včetně Keychainu)
xcodebuild -project apple/Shipard.xcodeproj -scheme Shipard -destination 'platform=iOS Simulator,name=iPhone 17' test

# podepsaný build — potřebuje Config/Local.xcconfig s Team ID; přepínače
# vyžádají certifikát a vývojový profil a zaregistrují Mac v týmu
xcodebuild -project apple/Shipard.xcodeproj -scheme Shipard -destination 'platform=macOS' -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
```

Archiv, notarizaci, nahrání do App Store Connect a tagy `apple-v…` dělá
jen člověk nebo CI (`docs/release.md`).
