# Apple — fáze 1: kostra aplikace, most a identita zařízení (#177 task 5a)

**Stav:** hotovo — implementováno 2026-11-28 (6 commitů), CI po pushi zelené; ruční ověření na Macu, iPadu a iPhonu prošlo 2026-11-29 (`docs/manual-testing.md`); Keychain na macOS doladil `tasks/apple-keychain-signing.md`

> Task pro Claude Code (6 commitů). Design: issue shipard#177. **První task
> tohoto repa** — staví kostru podle `shipard:docs/services.md` §11a
> a aplikaci pro macOS, iPadOS a iOS. Navazuje na tasky 1–4b v hlavním
> repu (kontrakt, webová strana mostu, server zařízení a tiskových úloh).
> Ruční ověření na iPhonu potřebuje hotový `shipard:tasks/native-app-prep.md`
> (platforma `ios` na serveru). Tisk je 5b, Bluetooth a čtečky 5c, profily
> a PIN task 6, `auth.external` task 7, vydávání task 8.

## Před implementací přečti

Hlavní repo si nejdřív stáhni: `scripts/shipard-ref.sh` → `.cache/shipard/`.

- `CLAUDE.md` v kořeni — vztah ke kontraktu, konvence, commity
- `shipard:docs/native-bridge.md` — **celý**; pro tento task hlavně §1,
  §2, §3.1–3.3, §7, §9 a §9a (simulace je vzor chování proti serveru)
- `shipard:docs/services.md` §3 (`CLAUDE.md`), §9, §11a (struktura repa,
  checklist souladu)
- `shipard:frontend/src/native/contract.js` — výčty a validátory kontraktu
- `shipard:frontend/src/native/mock/install.js` a `deviceKey.js` — jak
  simulace podepisuje, volá server a mapuje chyby; aplikace se chová stejně
- `shipard:frontend/src/api/config.js` — adresa API zdroje dat ze stránky (U45)
- `shipard:modules/core/devices/src/DeviceKey.php` — podepisovaný řetězec
  a kontrola P-256 na serveru
- `shipard:tests/Fixtures/Devices/` — fixture z WebCrypto a její generátor
  (vzor pro U48)
- `shipard:docs/rest-api.md` §2 (adresy ve vývoji) a §4 (obálka odpovědi,
  chyby)

## Kontext

Nativní aplikace je okno s `WKWebView`, ve kterém běží běžný Shipard,
a device hub pro periferie (#177 D1, D2). Webová strana mostu a server
jsou hotové a vyzkoušené se simulací mostu v prohlížeči. Tenhle task
postaví repo, aplikaci a skutečný most s capability `device`: aplikace se
otevře na portálu hostingu, webová aplikace v ní najde
`window.shipardNative`, administrátor zařízení zaregistruje z panelu Toto
zařízení a aplikace synchronizuje stav podepsanými voláními s klíčem
v Secure Enclave. Periferie zatím žádné nehlásí.

## Rozhodnutí a upřesnění (potvrzená 2026-11-28)

- **D34** — Task 5 je řada `apple-phase<N>` v tomto repu: 5a (tento task),
  5b síťové tiskárny a `print.submit`, 5c Bluetooth tiskárny a čtečky.
  Serverová strana v hlavním repu: `native-app-prep.md` (před ověřením
  5a) a `native-app-fixture.md` (po 5a — fixture z CryptoKitu
  v `DeviceKeyTest`, stav v kontraktu).
- **D35** — `apple/Shipard.xcodeproj` se **synchronizovanými složkami**
  a lokální Swift package `apple/ShipardKit` s veškerou logikou (most,
  originy, identita, podpis, klient serveru, později hub), testovaný
  `swift test` bez simulátoru. Cíl aplikace je tenký: okna, WebView,
  nativní obrazovky. Jeden multiplatformní cíl pro Mac, iPad a iPhone
  (nativní macOS, ne Catalyst). Bez XcodeGen a Tuistu, bez závislostí
  třetích stran.
- **D36** — Minimum macOS 26, iPadOS 26 a iOS 26 (aktuální hlavní verze
  a jedna předchozí); zvedá se s vydáním nové hlavní verze.
- **D37** — Povolené originy: seznam hostingů je součástí sestavení
  (`apple/Shipard/Resources/hostings.json` — portál a `baseDomain`). Ve v1
  testovací hosting: portál `https://home.shpd.dev/`, `baseDomain`
  `shpd.dev`; přepnutí na `shipard.app` je součást vydání (task 8).
  Povolený je `https://<baseDomain>` a `https://*.<baseDomain>` na
  výchozím portu. Vývojové sestavení (Debug) má v Nastavení ruční adresy:
  `https` kdekoli, `http` jen na privátní adrese IPv4 a `localhost`;
  výjimka ATS jen v Debug, Release ruční adresy nemá. Self-signed https se
  neřeší — ve vývoji stačí `http://<IP>/<ID>/app/`, podpis je nativní
  a zabezpečený kontext nepotřebuje.
- **D38** — Navigace: hlavní rámec zobrazí jen povolené originy, odkaz
  jinam otevře systém. `window.open` a `target=_blank` na povoleném
  originu otevře nové okno (macOS) nebo list (iPad, iPhone) — s mostem;
  jinam systémový prohlížeč. Stahování přes `WKDownload`.
- **D39** — Identita pro každou adresu API zdroje dat (kontrakt §1,
  #177 D33): `deviceId` (UUID v4) vznikne při prvním `info` v tom zdroji
  dat, klíč P-256 při prvním `device.register`. Klíč v Secure Enclave,
  jeho `dataRepresentation` v Keychainu jen pro toto zařízení; bez Secure
  Enclave (simulátor) softwarový klíč CryptoKitu v Keychainu
  (`keyStorage: keychain`). `DEVICE_REVOKED` smaže identitu jen toho
  zdroje dat.
- **D40** — macOS: App Sandbox a hardened runtime od prvního commitu;
  Bluetooth a USB přidají 5b a 5c. Team ID jen v negitovaném
  `apple/Config/Local.xcconfig`. Developer ID, notarizace a aktualizace
  až task 8.
- **D41** — iPhone patří do v1, ve stejném cíli jako iPad. Kontrakt dostane
  hodnotu `platform: "ios"` (přidání hodnoty výčtu verzi nemění, §2.4) —
  v hlavním repu `native-app-prep.md`.
- **U44** — Most: obálka jen v hlavním rámci a na povoleném originu,
  nativní kontrola původu u každého volání, odpověď obálkou `{ok, …}`
  převedenou v JS na reject objektem; metody kontraktu mimo 5a vrací
  `NOT_SUPPORTED` (oddíl Most).
- **U45** — `info.dataSource` stejným pravidlem jako `config.js`; vývojový
  origin bez ID zdroje dat v cestě → `null`.
- **U46** — Podepsaná volání: efemérní `URLSession`, nová výzva pro každé
  volání, hlavička `X-Shipard-App-Version`; `device.sync` = `self` +
  prázdné periferie + katalog profilů, jehož selhání sync neshodí;
  automatický sync jednou po startu.
- **U47** — WebView od začátku s úložištěm osobního profilu
  (`WKWebsiteDataStore(forIdentifier:)`), ať task 6 nestěhuje přihlášení.
- **U48** — Fixtures podpisu oběma směry; zdrojem pravdy je repo, které
  fixture vyrábí.
- **U49** — Testy `swift test` + `xcodebuild test` se skutečným
  `WKWebView`, `apple/scripts/test.sh` se souhrnem v
  `apple/.build/test-summary.txt`, CI podle cest.
- **U50** — Verze a číslo sestavení v `apple/Config/Version.xcconfig`
  (začátek `0.1.0` / `1`); O aplikaci ukazuje totéž co `info.app`.
  Automatické číslo sestavení až task 8.
- **U51** — Ruční ověření na volném zdroji dat vývojového serveru na Macu,
  iPadu a iPhonu (Hotovo když).
- **U52** — Vstup do nativních obrazovek: macOS menu aplikace; iPad
  a iPhone malé nativní tlačítko, které nepřekrývá ovládací prvky webové
  aplikace, na iPadu navíc menu lišta (SwiftUI `commands`). Pro nastavení
  tiskáren běžným uživatelem (5b) se ke vstupu vrátíme.

## Struktura

```
apple/
├── CLAUDE.md                    # konvence platformy
├── Shipard.xcodeproj            # cíle a odkazy; složky synchronizované
├── Shipard/                     # cíl aplikace — tenký
│   ├── App/                     # @main, scény, menu (commands)
│   ├── Web/                     # WKWebView, delegáti navigace, oken, stahování
│   ├── Screens/                 # O aplikaci, Nastavení, chyba načtení
│   ├── Resources/               # hostings.json, Assets, Info.plist
│   └── Shipard.entitlements     # macOS: sandbox
├── ShipardTests/                # xcodebuild test — most ve skutečném WKWebView
├── ShipardKit/                  # Swift package — veškerá logika
│   ├── Package.swift
│   ├── Sources/ShipardKit/      # Bridge/, Origins/, Device/, Server/
│   │   └── Resources/bridge.js  # obálka window.shipardNative
│   ├── Sources/make-device-fixture/
│   └── Tests/ShipardKitTests/
├── Config/                      # Base, Debug, Release, Version, Local.example
└── scripts/test.sh
testing/
├── README.md
└── fixtures/devices/            # webcrypto-es256.json (kopie), cryptokit-es256.json
```

Členění uvnitř `ShipardKit` je návrh — drž se ho, pokud kód nepovede jinam,
a skutečnost zapiš do `docs/architecture.md`.

## Projekt a sestavení

- Bundle ID `app.shipard.client`, název Shipard. Bundle ID je trvalý —
  váže se na něj záznam v App Store Connect, položky Keychainu (klíče
  zařízení) a na macOS kontejner sandboxu; neměnit. Jeden cíl s
  destinacemi Mac, iPad a iPhone; ne Mac Catalyst ani „Designed for iPad“.
- Swift 6 s úplnou kontrolou souběžnosti, SwiftUI. Minimum podle D36.
- **Nastavení sestavení jen v xcconfig**, ne v projektu:
  `Config/Base.xcconfig` (bundle ID, minimum systémů, Swift, na konci
  `#include? "Local.xcconfig"`), `Debug.xcconfig`, `Release.xcconfig`,
  `Version.xcconfig` (U50), `Local.example.xcconfig`
  (`DEVELOPMENT_TEAM = `).
- `Info.plist`: `NSLocalNetworkUsageDescription` — vývojový server a později
  tiskárny v místní síti (na macOS i iOS se systém ptá na oprávnění Místní
  síť). ATS: výjimka `NSAllowsArbitraryLoads` **jen v Debug** kvůli ručním
  adresám (například samostatný Info.plist pro Debug přes xcconfig);
  Release bez výjimek.
- macOS entitlements: `com.apple.security.app-sandbox`,
  `com.apple.security.network.client`,
  `com.apple.security.files.user-selected.read-write`; hardened runtime
  zapnutý.
- Bez Teamu (CI, čistý klon) se staví bez podpisu nebo ad-hoc. Keychain pak
  v běžící aplikaci nemusí fungovat — `device.register` vrátí
  `INTERNAL_ERROR` se zprávou pro vývojáře; testy Keychain nepotřebují.

## Aplikace

### Okna a WebView

- SwiftUI obaluje `WKWebView` (`NSViewRepresentable` /
  `UIViewRepresentable`) — **ne SwiftUI `WebView`**: most potřebuje plnou
  kontrolu nad `WKUserContentController` a delegáty navigace, nových oken
  a stahování (#177 D2).
- `WKWebViewConfiguration` s úložištěm
  `WKWebsiteDataStore(forIdentifier:)` a UUID **osobního profilu**, které
  vznikne při prvním spuštění (U47). Všechna okna sdílí jedno úložiště.
- Start: posledně navštívená adresa na povoleném originu, jinak portál
  hostingu (D37).
- macOS: víc oken (⌘N otevře okno na startovní adrese); menu Zobrazení —
  Načíst znovu (⌘R), Zpět, Vpřed, zvětšení stránky. iPad a iPhone:
  WebView přes celou obrazovku v bezpečné oblasti.
- Stránka se nenačte (server nedostupný, bez sítě) → nativní obrazovka
  s tlačítkem Zkusit znovu. Aplikace funguje jen online (kontrakt §1).

### Navigace a stahování (D38)

- `decidePolicyFor navigationAction`: hlavní rámec na povoleném originu
  povolit; jinak zrušit, `http(s)` otevřít v systémovém prohlížeči,
  `mailto:` a `tel:` systémem, ostatní schémata zahodit. Podrámce povolit
  — most v nich není.
- `createWebViewWith` (nové okno): povolený origin → nové okno nebo list
  s **předanou konfigurací** (jinak nefungují adresy `blob:`
  a `window.opener`); jinam systémový prohlížeč a `nil`.
- `WKDownload` pro odpověď s `Content-Disposition: attachment` nebo s typem,
  který WebView nezobrazí: macOS panel Uložit; iPad a iPhone dočasný soubor
  a list sdílení.
- Přihlášení přes externího poskytovatele identity (Google, GitHub, Entra)
  v 5a skončí v systémovém prohlížeči — řeší task 7 (`auth.external`).
  Místní přihlášení a SSO portál ↔ zdroj dat zůstávají na povolených
  originech.

### Nativní obrazovky (U52)

- **O aplikaci** — verze a číslo sestavení shodné s `info.app` (U50).
  macOS standardní panel, iPad a iPhone obrazovka v Nastavení.
- **Nastavení** — Release: O aplikaci. Debug navíc ruční adresy vývojového
  serveru (D37) a přehled identit: adresa zdroje dat, `deviceId`, uložení
  klíče, režim — nikdy klíče.
- **Vstup**: macOS menu aplikace (O aplikaci, Nastavení ⌘,). iPad a iPhone
  malé nativní tlačítko, které nepřekrývá ovládací prvky webové aplikace;
  na iPadu navíc menu lišta (SwiftUI `commands`).

## Most

- Obálka `bridge.js` (prostředek `ShipardKit`) se vkládá jako
  `WKUserScript` na začátek dokumentu, `forMainFrameOnly: true`, ve světě
  `WKContentWorld.page`. Do zdrojového textu se při sestavení konfigurace
  vloží seznam povolených originů; obálka vznikne jen, když je
  `location.origin` v seznamu. Objekt je zmrazený a vlastnost
  `window.shipardNative` nejde přepsat (`configurable: false`).
- `call(method, params)` posílá `{method, params}` handleru `shipard`
  (`WKScriptMessageHandlerWithReply`, svět `page`). **Nativní strana
  odpovídá vždy obálkou** `{ok: true, result}` nebo
  `{ok: false, error: {code, message, details?}}`; obálka v JS z ní udělá
  resolve, nebo reject **objektem** podle §2.3. Chybový řetězec
  `replyHandler` by v JS skončil jako `Error` se zprávou, ne jako objekt
  s `code`.
- **Kontrola původu u každého volání** je nativní a ta rozhoduje:
  `frameInfo.isMainFrame` a `frameInfo.securityOrigin` (schéma, host, port)
  proti seznamu povolených originů. Volání odjinud se neprovede —
  `NOT_SUPPORTED` a záznam do logu.
- Parametry: `method` je řetězec, `params` objekt nebo chybí; jinak
  `INVALID_PARAMS`.
- Metody v 5a: `info`, `device.register`, `device.sync`. Ostatní metody
  kontraktu (`device.enroll`, `peripherals.list`, `print.submit`,
  `session.lock`, `session.take`, `auth.external`) → `NOT_SUPPORTED`,
  cokoli jiného → `UNKNOWN_METHOD`. Seznam metod kontraktu je na jednom
  místě v `ShipardKit`.
- Dispečer mostu v `ShipardKit` nezávisí na WebKitu: vstup je metoda,
  parametry a kontext volání (adresa stránky, origin, hlavní rámec), výstup
  obálka odpovědi — testuje se `swift test`.

### `info` (§3.1)

| Pole | V 5a |
|---|---|
| `apiVersion` | `1` |
| `app.version`, `app.build` | `CFBundleShortVersionString`, `CFBundleVersion` (U50) |
| `platform` | `macos`; na iPadu `ipados`, na iPhonu `ios` (podle `userInterfaceIdiom`) |
| `osVersion` | verze systému, např. `26.1` |
| `dataSource` | U45 |
| `deviceId` | D39; `null` mimo zdroj dat |
| `keyStorage` | kde klíč je; bez klíče, kde bude — `secureEnclave`, když je Secure Enclave k dispozici, jinak `keychain` |
| `mode` | stav z posledního `device.sync`, jinak `unregistered` |
| `profile` | `null` — i v režimu `shared` až do tasku 6 |
| `capabilities` | `["device"]` na stránce zdroje dat, mimo zdroj dat `[]` |

### Adresa zdroje dat (U45)

Z adresy stránky volajícího hlavního rámce, stejně jako `config.js`:

- cesta začíná ID zdroje dat (regulární výraz z `config.js`, např.
  `/test-test-test-test/app/`) → `<origin>/<ID>/api/v1`,
- origin hostingu (D37) → `<origin>/api/v1`,
- jinak (ruční vývojový origin bez ID v cestě, např. `/_dev/`) → `null`;
  metody `device.*` tam vrací `NOT_SUPPORTED` (kontrakt §1).

## Identita a podepsaná volání

- **`IdentityStore`** (protokol; Keychain v aplikaci, paměť v testech):
  jedna položka Keychainu (`kSecClassGenericPassword`, služba
  `app.shipard.client.device`, účet = adresa API zdroje dat) nese `deviceId`,
  druh a data klíče a stav ze synchronizace (`mode`, `name`). Dostupnost
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, na macOS
  `kSecUseDataProtectionKeychain`. Smazání identity při `DEVICE_REVOKED`
  je jedna operace.
- **Klíč** (D39): `SecureEnclave.P256.Signing.PrivateKey` s přístupem jen
  `privateKeyUsage` (podpis bez potvrzení uživatelem); bez Secure Enclave
  `P256.Signing.PrivateKey`.
- **`DeviceSigner`** skládá řetězec
  `shipard-device-v1|<účel>|<deviceId>|<výzva>` (UTF-8) na **jednom
  místě**, podepisuje (`signature(for:)` = ECDSA se SHA-256), vrací podpis
  DER v base64; veřejný klíč SPKI DER v base64 (`derRepresentation`).
- **`DeviceClient`** — `URLSession` s efemérní konfigurací (žádné cookies
  ani cache WebView), časový limit 15 s:
  - `POST <dataSource>/_devices/challenge` s `{deviceId, purpose}` →
    výzva, **pro každé podepsané volání nová**,
  - podepsaná volání s hlavičkami `X-Shipard-Device`,
    `X-Shipard-Challenge`, `X-Shipard-Signature`, `X-Shipard-App-Version`,
  - obálka `{success, data}` / `{success: false, error}` (rest-api §4).
- **Chyby jako simulace** (`mock/install.js`): `DEVICE_UNKNOWN` →
  `NOT_REGISTERED`; `DEVICE_REVOKED` → smazat identitu zdroje dat a vrátit
  `DEVICE_REVOKED`; server nedostupný nebo vypršel časový limit →
  `NETWORK_ERROR`; jiná chyba serveru → `SERVER_ERROR` s
  `details {status, code}`.

### `device.register` (§3.2)

- `challenge` je neprázdný řetězec, jinak `INVALID_PARAMS`; mimo zdroj dat
  `NOT_SUPPORTED`.
- Klíč vznikne, když ještě není (D39); podpis s účelem `register`.
- Výsledek `{deviceId, algorithm: "ES256", publicKey, signature}`. Metoda
  server nevolá a stav nemění — ten přinese až `device.sync`.

### `device.sync` (§3.3, U46)

1. podepsané `GET /_devices/self` (účel `self`) → uloží `mode` a `name`,
2. podepsané `PUT /_devices/self/peripherals` s `{peripherals: []}` (účel
   `peripherals`) — aplikace v 5a periferie nemá,
3. podepsané `GET /_devices/printer-profiles` (účel `printer-profiles`) →
   katalog si uloží pro 5b; **jeho selhání synchronizaci neshodí**,
4. vrátí `info`.

- Bez klíče (zařízení v tomto zdroji dat ještě nepodepisovalo) →
  `NOT_REGISTERED` bez volání serveru.
- Souběžný sync téhož zdroje dat se nespouští dvakrát — druhé volání počká
  na výsledek prvního.
- Aplikace sync spustí sama jednou po startu, při prvním načtení stránky
  zdroje dat, pro který má uložený klíč.

## Fixtures (U48)

- `testing/fixtures/devices/webcrypto-es256.json` — kopie
  `shipard:tests/Fixtures/Devices/webcrypto-es256.json` beze změny (pole
  `source` už má). `testing/fixtures/devices/README.md` říká, odkud která
  fixture je a že se kopie mění jen novou kopií.
- `testing/fixtures/devices/cryptokit-es256.json` vyrobí spustitelný cíl
  `make-device-fixture` (`swift run make-device-fixture > …`) ve **stejném
  tvaru** jako fixture z WebCrypto: `source`
  (`CryptoKit (P256.Signing) via apple/ShipardKit make-device-fixture`),
  `algorithm`, `deviceId`, `publicKey`, `signatures` — čtyři kola účelů
  `register`, `self`, `peripherals` a `printer-profiles` (DER má proměnnou
  délku, jeden vzorek by nepokryl všechny tvary). Podepisuje **týž**
  `DeviceSigner` jako aplikace, softwarovým klíčem — kódování veřejného
  klíče i podpisu je stejné jako u klíče ze Secure Enclave. Fixture se
  vyrobí jednou a commituje.
- Swift test ověří podpisy z WebCrypto i z CryptoKitu, shodu
  `signingString` s řetězcem z `DeviceSigner` a že jiný účel nebo výzva
  neprojde.
- Do hlavního repa fixture zkopíruje `shipard:tasks/native-app-fixture.md`
  (po tomto tasku).

## Testy (U49)

- **`swift test`** v `apple/ShipardKit`:
  - dispečer mostu — směrování, `UNKNOWN_METHOD`, `NOT_SUPPORTED`,
    `INVALID_PARAMS`, stránka mimo zdroj dat, tvar obálky odpovědi,
  - originy — hosting a jeho subdomény, hranice tečky (`evilshpd.dev`
    neprojde), port, `http` jen na privátní adrese a jen v Debug, v Release
    nic ručního,
  - adresa zdroje dat (U45) — ID v cestě, hosting, vývojový origin bez ID,
  - podepisovaný řetězec, kódování a fixtures,
  - `DeviceClient` proti falešnému serveru (`URLProtocol`): pořadí volání
    a hlavičky, nová výzva pro každé, `DEVICE_UNKNOWN` → `NOT_REGISTERED`,
    `DEVICE_REVOKED` smaže identitu, selhání katalogu sync neshodí,
    `SERVER_ERROR` s `details`, `NETWORK_ERROR`,
  - `IdentityStore` v paměti — identita pro každý zdroj dat zvlášť.
- **`xcodebuild test`** na macOS (`ShipardTests`): skutečný `WKWebView`
  s `loadHTMLString` — obálka na povoleném originu je, na nepovoleném
  a v iframe není; `info` se vyřeší s `apiVersion: 1`; neznámá metoda se
  zamítne objektem s `code: "UNKNOWN_METHOD"`; přímé volání handleru
  z nepovoleného originu neprojde.
- **`apple/scripts/test.sh`** pustí obojí a build pro iOS
  (`generic/platform=iOS`, bez podpisu). Souhrn — datum,
  `git rev-parse --short HEAD`, výsledek a počty každého kroku, názvy
  padlých testů — zapíše do `apple/.build/test-summary.txt`; odtud ho čte
  Claude v chatu. Při chybě nenulový exit.
- **CI** `.github/workflows/apple.yml`: spouští ho změna `apple/**`,
  `testing/**` nebo samotného workflow; `swift test` a build pro macOS
  a iOS bez podpisu, na runneru s Xcode pro SDK 26 a novější.

## Kostra repa (§11a)

- `apple/CLAUDE.md` — konvence platformy: struktura, logika v `ShipardKit`
  a tenký cíl aplikace, Swift 6 a souběžnost, synchronizované složky
  (projekt se ručně mění jen kvůli cílům; nastavení jsou v xcconfig),
  žádné závislosti třetích stran bez rozhodnutí v #177, příkazy
  (`swift test`, `scripts/test.sh`, podepsaný build přes `xcodebuild`
  s `-allowProvisioningUpdates`).
- `docs/README.md` (index), `docs/architecture.md` (vrstvy, tok volání
  mostu, originy, identita a podepsaná volání, kde co v kódu je),
  `docs/development.md` (Xcode, přihlášení Apple účtu a Team,
  `Local.xcconfig`, zařízení a Režim pro vývojáře, zapnutí hooků,
  `scripts/test.sh`, ruční adresa vývojového serveru, jen volný zdroj dat),
  `docs/release.md` (kostra toho, co přinese task 8: Developer ID,
  notarizace, aktualizace, App Store a TestFlight, tagy `apple-v…`,
  přepnutí hostingu na `shipard.app`, zvednutí minima systémů),
  `docs/troubleshooting.md` (Místní síť, ATS, Keychain bez Teamu, Secure
  Enclave v simulátoru, most chybí = origin mimo seznam).
- `testing/README.md` — co je společné pro platformy.
- `.githooks/pre-commit` — `python3 scripts/tasks-index.py --check`
  a `scripts/check-sensitive.py` (kopie z hlavního repa; vzor ID zdroje
  dat a `.git/sensitive-terms`). Zapnutí `git config core.hooksPath
  .githooks` je v `docs/development.md`.
- `README.md` — v tabulce podpory `info`, `device.register`,
  `device.sync` „ano“.
- `CLAUDE.md` — architektura a dokumentace podle skutečnosti, poznámka
  „vznikají v `tasks/apple-phase1.md`“ pryč.

## Commity

1. `feat(apple): projekt, ShipardKit a okno s WebView na portálu hostingu (#177 D35–D38, D40, D41, U47, U52)` — projekt, xcconfig, entitlements, Info.plist, `hostings.json`, okna, navigace, stahování, O aplikaci, Nastavení
2. `feat(bridge): most window.shipardNative, originy a info (#177 U44, U45, U50)` — obálka, dispečer, kontrola původu, `info`, testy včetně `WKWebView`
3. `feat(device): identita zařízení, device.register a device.sync (#177 D39, U46)` — `IdentityStore`, `DeviceSigner`, `DeviceClient`, automatický sync, testy proti falešnému serveru
4. `test(device): fixtures podpisu WebCrypto a CryptoKit (#177 U48)`
5. `chore(apple): scripts/test.sh, CI a pre-commit (#177 U49)`
6. `docs: dokumentace repa a platformy, task 5a hotový (#177)` — `docs/`, `apple/CLAUDE.md`, `testing/README.md`, `README.md`, `CLAUDE.md`, **Stav**, `python3 scripts/tasks-index.py`

## Hotovo když

- [x] `apple/scripts/test.sh` projde a zapíše souhrn; workflow CI existuje
      a po pushi prošel (2026-11-28)
- [x] (člověk) na Macu se aplikace otevře na portálu `home.shpd.dev`;
      odkaz mimo povolené originy otevře prohlížeč; nové okno z povoleného
      originu má most; stažená příloha jde uložit
- [x] (člověk) Debug: ruční adresa vývojového serveru (`http://<IP>/`)
      funguje; Release ruční adresy ani výjimku ATS nemá
- [x] (člověk) na volném zdroji dat vývojového serveru na Macu: stránka
      Most v `/_dev/` ukáže skutečný most, ne simulaci; Nastavení →
      Zařízení → Toto zařízení → Registrovat → záznam s platformou
      `macos`, `keyStorage` `secureEnclave` a verzí aplikace;
      Synchronizovat projde; Zneplatnit → `device.sync` vrátí
      `DEVICE_REVOKED` a identita zmizí z Nastavení; nová registrace =
      nové `deviceId`
- [x] (člověk) totéž na iPadu (`ipados`) a na iPhonu (`ios`, po
      `shipard:tasks/native-app-prep.md`) na skutečném zařízení;
      v simulátoru `keyStorage` `keychain`
- [x] O aplikaci ukazuje verzi a číslo sestavení shodné s `info.app`
- [x] `testing/fixtures/devices/` má obě fixtures a Swift test je ověří
- [x] checklist souladu `shipard:docs/services.md` §11a splněný kromě
      vydání (tagy, podpisové klíče v GitHub environments — task 8);
      falešná tiskárna v `testing/` přijde s tiskem (5b)
- [x] dokumentace, `README.md`, `CLAUDE.md`, hlavička **Stav** a index
      tasků aktualizované

## Mimo tento task

- Síťové tiskárny, `peripherals.list`, `print.submit`,
  `shipard:peripheral`, falešná tiskárna — 5b
- Bluetooth tiskárny a čtečky, `shipard:scan` — 5c
- Profily, zařazení, PIN, zamčení, `session.*` — task 6
- `auth.external` — task 7
- Vydání: Developer ID, notarizace, aktualizace, App Store a TestFlight,
  automatické číslo sestavení, přepnutí na `shipard.app` — task 8
- App-Bound Domains (`WKAppBoundDomains`) jako další pojistka originů —
  zvážit s vydáním
- Vstup do nativního nastavení z menu webové aplikace (změna kontraktu) —
  zvážit s 5b
