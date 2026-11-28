# Architektura

Aplikace je okno s `WKWebView`, ve kterém běží běžný Shipard, a nativní
část, se kterou webová aplikace mluví přes most `window.shipardNative`
(#177 D1, D2). Kontrakt mostu a volání serveru je v
`shipard:docs/native-bridge.md`; tento dokument popisuje, jak ho plní
platforma Apple po tasku 5a (`tasks/apple-phase1.md`).

Stav: most s `info`, `device.register` a `device.sync` (capability
`device`). Periferie, tisk, profily, PIN a `auth.external` zatím ne.

## 1. Vrstvy

```
┌──────────────────────────────────────────────────────────────┐
│ Webová aplikace (SPA) ve WKWebView                           │
│   window.shipardNative.call(method, params)                  │
└───────────────▲──────────────────────────────────────────────┘
                │ obálka bridge.js  →  handler zpráv „shipard“
┌───────────────┴──────────────────────────────────────────────┐
│ Cíl aplikace  apple/Shipard/  (tenký, @MainActor)            │
│   App/      ShipardApp, AppModel, BrowserCommands            │
│   Web/      BrowserModel, WebCoordinator, BridgeMessageHandler│
│   Screens/  SettingsView, LoadErrorView, FloatingMenuButton  │
└───────────────┬──────────────────────────────────────────────┘
                │ hodnoty (URL, origin, JSON) — žádný WebKit
┌───────────────▼──────────────────────────────────────────────┐
│ ShipardKit  apple/ShipardKit/  (veškerá logika)              │
│   Origins/  OriginPolicy, NavigationPolicy, ManualAddress    │
│   Bridge/   BridgeDispatcher, DataSourceAddress, BridgeScript│
│   Device/   DeviceService, DeviceSigner, IdentityStore, klíče│
│   Server/   DeviceClient                                     │
└───────────────┬──────────────────────────────────────────────┘
                │ podepsaná volání /_devices/*
┌───────────────▼──────────────────────────────────────────────┐
│ Server Shipardu — API zdroje dat                             │
└──────────────────────────────────────────────────────────────┘
```

Závislosti tečou jedním směrem: cíl aplikace → `ShipardKit` → Foundation,
CryptoKit a Security. `ShipardKit` nezná WebKit ani UI, proto se celý
testuje `swift test`.

## 2. Kde co v kódu je

| Co | Kde |
|---|---|
| Seznam hostingů sestavení | `apple/Shipard/Resources/hostings.json` → `HostingList` |
| Povolené originy | `ShipardKit/Origins/OriginPolicy.swift`, `Hosting.swift` |
| Ruční adresy (jen Debug) | `Origins/ManualAddress.swift`; ukládá `AppModel` |
| Rozhodnutí o navigaci a nových oknech | `Origins/NavigationPolicy.swift` |
| Kdy se odpověď stahuje | `Origins/DownloadPolicy.swift` |
| Výčty kontraktu (metody, kódy, platformy) | `Bridge/BridgeContract.swift` |
| Obálka `window.shipardNative` | `ShipardKit/Resources/bridge.js`, `Bridge/BridgeScript.swift` |
| Dispečer mostu a `info` | `Bridge/BridgeDispatcher.swift` |
| Adresa API zdroje dat stránky | `Bridge/DataSourceAddress.swift` |
| Podepisovaný řetězec, podpis, kódování | `Device/DeviceSigner.swift` |
| Klíč (Secure Enclave / softwarový) | `Device/DeviceSigningKey.swift` |
| Identity (Keychain / paměť) | `Device/IdentityStore.swift` |
| `device.register`, `device.sync`, mapování chyb | `Device/DeviceService.swift` |
| Volání serveru, výzvy, hlavičky | `Server/DeviceClient.swift` |
| Verze aplikace | `App/AppVersion.swift` ← `Config/Version.xcconfig` |
| Okna, úložiště WebView, vložení mostu | `apple/Shipard/App/AppModel.swift` |
| Delegáti WebView a stahování | `apple/Shipard/Web/WebCoordinator.swift` |
| Napojení mostu na WebKit | `apple/Shipard/Web/BridgeMessageHandler.swift` |

## 3. Okna a WebView

- `WKWebView` obalený pro SwiftUI (`WebViewContainer`), ne SwiftUI
  `WebView` — most potřebuje `WKUserContentController` a delegáty navigace,
  nových oken a stahování. WebView vlastní `BrowserModel`, pohled ho jen
  ukazuje.
- **Úložiště osobního profilu** (#177 U47): `WKWebsiteDataStore(forIdentifier:)`
  s UUID, které vznikne při prvním spuštění (`personalProfileID`
  v nastavení aplikace). Všechna okna sdílí jedno úložiště a jeden
  `WKUserContentController`. Profily sdíleného pracoviště přidá task 6.
- **Start**: posledně navštívená adresa, pokud je pořád na povoleném
  originu, jinak portál prvního hostingu (`OriginPolicy.startURL`).
- **macOS**: `WindowGroup` s víc okny (⌘N = okno na startovní adrese),
  menu Zobrazení (Načíst znovu, Zpět, Vpřed, zvětšení), Nastavení ⌘,
  a standardní panel O aplikaci.
- **iPad a iPhone**: WebView v bezpečné oblasti. Vstup do Nastavení
  (s O aplikaci) je malé tlačítko nad WebView, které jde přetáhnout do
  kteréhokoli rohu, aby nepřekrývalo ovládání webové aplikace; na iPadu
  navíc menu lišta (#177 U52).
- **Chyba načtení** (server nedostupný, bez sítě): nativní obrazovka
  s tlačítkem Zkusit znovu. Aplikace funguje jen online.

### Navigace, nová okna, stahování (#177 D38)

`WebCoordinator` se u každé navigace zeptá `NavigationPolicy`:

| Navigace hlavního rámce | Co se stane |
|---|---|
| `http(s)` na povoleném originu | zobrazí se |
| `http(s)` jinam | zruší se, adresu otevře systémový prohlížeč |
| `mailto:`, `tel:` | předá se systému |
| `about:blank`, `blob:` povoleného originu | zobrazí se |
| cokoli jiného (`file:`, `data:`, vlastní schémata) | zahodí se |

Podrámce se nehlídají — most v nich není.

`window.open` a `target=_blank`: povolený origin dostane nové okno
(macOS) nebo list (iPad, iPhone) — WebView se vytváří **s předanou
konfigurací**, jinak nefunguje `window.opener` ani adresy `blob:`. Jiná
webová adresa jde do systémového prohlížeče. Přihlášení přes externího
poskytovatele identity proto zatím končí v prohlížeči (task 7).

Stahuje se odpověď s `Content-Disposition: attachment` nebo s typem, který
WebView nezobrazí (`WKDownload`): na macOS panel Uložit, na iPadu a iPhonu
dočasný soubor a list sdílení.

## 4. Povolené originy (#177 D37)

Jediné místo, které o originech rozhoduje, je `OriginPolicy`:

- **Hostingy** ze `hostings.json` (portál a `baseDomain`): povolený je
  `https://<baseDomain>` a `https://*.<baseDomain>` na výchozím portu.
  Hranice domény je tečka — `evilshpd.dev` doméně `shpd.dev` nepatří.
  Ve verzi 1 testovací hosting `home.shpd.dev` / `shpd.dev`; přepnutí na
  produkční je součást vydání (task 8).
- **Ruční adresy** — jen vývojové sestavení (Debug): `https` kdekoli,
  `http` jen na privátní adrese IPv4 (10/8, 172.16/12, 192.168/16), smyčce
  a `localhost`. Povoluje se přesně origin adresy (schéma, host, port).
  V Release kód ručních adres vůbec není (`#if DEBUG`) a `OriginPolicy`
  dostává prázdný seznam.

Origin se porovnává ve tvaru `location.origin`: malými písmeny, bez
výchozího portu (`WebOrigin`).

## 5. Most

### Vložení

`AppModel` při startu přidá do sdíleného `WKUserContentController`:

- handler zpráv `shipard` (`WKScriptMessageHandlerWithReply`) ve světě
  stránky,
- `WKUserScript` s obálkou `bridge.js` — na začátek dokumentu, jen hlavní
  rámec, svět stránky. Do zdrojového textu se doplní seznam povolených
  originů; mimo ně objekt nevznikne. Objekt je zmrazený a vlastnost
  `window.shipardNative` nejde přepsat ani smazat.

Po změně ručních adres se skript vkládá znovu; načtené stránky ho
dostanou po novém načtení, nativní kontrola původu platí hned.

### Tok volání

```
SPA            window.shipardNative.call('device.sync')
bridge.js      postMessage({method, params})          → handler „shipard“
BridgeMessageHandler
               z WKScriptMessage vezme tělo, frameInfo.isMainFrame,
               frameInfo.securityOrigin a adresu dokumentu rámce
BridgeDispatcher (ShipardKit)
  1. kontrola původu: hlavní rámec + povolený origin, jinak NOT_SUPPORTED
     a záznam v logu — rozhoduje tahle kontrola, ne obálka v JS
  2. tvar zprávy: method řetězec (jinak INVALID_PARAMS), metoda
     z kontraktu (jinak UNKNOWN_METHOD), params objekt nebo nic
     (jinak INVALID_PARAMS), metoda nabízená touto verzí
     (jinak NOT_SUPPORTED)
  3. adresa zdroje dat stránky
  4. metoda
               ← obálka {ok: true, result} | {ok: false, error}
bridge.js      resolve(result) | reject({code, message, details?})
```

Nativní strana odpovídá **vždy obálkou**. Chybový řetězec `replyHandler`
by v JS skončil jako `Error` se zprávou, ne jako objekt s `code`.

Volání z cizího originu nebo z podrámce dostane jen `NOT_SUPPORTED` — ani
neznámá metoda odtud o mostu nic neprozradí.

### Metody

| Metoda | Stav |
|---|---|
| `info` | vždy |
| `device.register`, `device.sync` | na stránce zdroje dat; mimo něj `NOT_SUPPORTED` |
| `device.enroll`, `peripherals.list`, `print.submit`, `session.lock`, `session.take`, `auth.external` | `NOT_SUPPORTED` (další tasky) |
| cokoli jiného | `UNKNOWN_METHOD` |

`info`: `platform` je `macos`, na iPadu `ipados`, na iPhonu `ios` (podle
`userInterfaceIdiom`); `keyStorage` říká, kde klíč je, a dokud není, kde
bude; `mode` je stav z poslední synchronizace; `profile` je `null`
i v režimu `shared` až do tasku 6; `capabilities` je `["device"]` na
stránce zdroje dat a `[]` mimo něj.

### Adresa zdroje dat (#177 U45)

`DataSourceAddress` ji počítá z adresy dokumentu volajícího rámce stejně
jako webová aplikace (`shipard:frontend/src/api/config.js`):

| Stránka | `info.dataSource` |
|---|---|
| cesta začíná ID zdroje dat (`/test-test-test-test/app/`) | `<origin>/<ID>/api/v1` |
| origin hostingu | `<origin>/api/v1` |
| ruční vývojový origin bez ID v cestě (`/_dev/`) | `null` |

Webová aplikace porovnává `info.dataSource` s `location.origin +
API_BASE_URL` znak po znaku — proto tvar originu bez výchozího portu
a test, který shodu hlídá ve skutečném `WKWebView`.

## 6. Identita zařízení a podepsaná volání

Identita platí **pro jednu adresu API zdroje dat** (kontrakt §1, #177
D33, D39):

- **`deviceId`** — UUID v4 malými písmeny; vzniká při prvním `info` ve
  zdroji dat. Server ho porovnává přesně a je součástí podpisu, po vzniku
  se nemění.
- **Klíč P-256** — vzniká při prvním `device.register`. V Secure Enclave
  (`SecureEnclave.P256.Signing.PrivateKey`, přístup jen `privateKeyUsage`
  — podpis bez potvrzení uživatelem); kde Secure Enclave není (simulátor),
  softwarový klíč CryptoKitu. `info.keyStorage` pak hlásí `keychain`.
- **Uložení** — jedna položka Keychainu na zdroj dat
  (`kSecClassGenericPassword`, služba `app.shipard.client.device`, účet =
  adresa API): `deviceId`, druh a data klíče, `mode` a `name` z poslední
  synchronizace. Jen pro toto zařízení
  (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), Keychain chráněný
  daty. U Secure Enclave jsou „data klíče“ jen odkaz použitelný na tomto
  zařízení.

`DeviceSigner` je jediné místo, kde se skládá
`shipard-device-v1|<účel>|<deviceId>|<výzva>`; podpis je ECDSA se SHA-256,
DER v base64, veřejný klíč SPKI DER v base64.

### `device.register`

Podepíše výzvu s účelem `register`. Klíč, který by aplikace neuměla
uložit, nepoužije — nejdřív identita do Keychainu, potom podpis. Server
nevolá a stav nemění; ten přinese `device.sync`.

### `device.sync`

```
1. GET /_devices/self               (účel self)             → mode, name
2. PUT /_devices/self/peripherals   (účel peripherals)      {peripherals: []}
3. GET /_devices/printer-profiles   (účel printer-profiles) → katalog pro 5b
4. vrátí info
```

- Každé podepsané volání má **novou výzvu** (`POST /_devices/challenge`)
  a hlavičky `X-Shipard-Device`, `X-Shipard-Challenge`,
  `X-Shipard-Signature`, `X-Shipard-App-Version`.
- `DeviceClient` používá efemérní `URLSession` — žádné cookies ani cache
  WebView, časový limit 15 s. Session uživatele podepsané volání nenese.
- Bez klíče → `NOT_REGISTERED` bez volání serveru.
- Souběžná volání pro tentýž zdroj dat se slučují — další počkají na
  výsledek prvního.
- Selhání katalogu profilů synchronizaci neshodí. Katalog se drží v paměti
  do konce běhu; po startu ho přinese automatický sync.
- **Automatický sync**: jednou po startu, při prvním načtení stránky
  zdroje dat, pro který je uložený klíč. Chyba se jen zaznamená.

### Chyby serveru

| Server | Most | Co se stane s identitou |
|---|---|---|
| `DEVICE_UNKNOWN` | `NOT_REGISTERED` | zůstává (`deviceId` i klíč); režim se vrátí na `unregistered` |
| `DEVICE_REVOKED` | `DEVICE_REVOKED` | smaže se identita **jen tohoto** zdroje dat; další práce = nové `deviceId` a nový klíč |
| nedostupný, vypršel limit | `NETWORK_ERROR` | beze změny |
| jiná chyba, odpověď mimo obálku | `SERVER_ERROR` s `details {status, code}` | beze změny |

Mapování je stejné jako v simulaci mostu
(`shipard:frontend/src/native/mock/install.js`). Jeden rozdíl:
po `DEVICE_UNKNOWN` aplikace vrací `info.mode` na `unregistered` —
`mode` je stav z poslední synchronizace a ta řekla, že server zařízení
nezná; panel Toto zařízení tak znovu nabídne registraci.

### Bez Keychainu

Sestavení bez Teamu (ad-hoc, CI) Keychain chráněný daty nemá. Na macOS
ho má jen sestavení s vývojovým profilem — s Teamem ho zajišťuje
`keychain-access-groups` v `Shipard-Team.entitlements`
(`docs/development.md` → S Teamem). `info`
funguje dál — `deviceId` se drží po dobu běhu — ale `device.register`
vrací `INTERNAL_ERROR` se zprávou pro vývojáře
(`docs/troubleshooting.md`).

## 7. Testy

| Kde | Co hlídá |
|---|---|
| `ShipardKit/Tests` (`swift test`) | originy a navigace, dispečer a tvar obálky, adresa zdroje dat, podpis a fixtures, `DeviceService` a `DeviceClient` proti falešnému serveru |
| `ShipardTests` (`xcodebuild test`) | obálka, handler a kontrola původu ve skutečném `WKWebView`; `KeychainIdentityStore` (simulátor, podepsané sestavení) |
| `testing/fixtures/devices/` | podpisy WebCrypto ↔ CryptoKit oběma směry |

Falešný server (`FakeDeviceServer`) se chová jako `core.devices`:
jednorázové výzvy vázané na účel a zařízení, ověření podpisu veřejným
klíčem z registrace, obálka `{success, data}` / `{success: false, error}`.

Spouštění a souhrn: `apple/scripts/test.sh` (`docs/development.md`).
