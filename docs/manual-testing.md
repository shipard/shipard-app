# Ruční ověření krok za krokem

Návod pro ruční body z `Hotovo když` v tascích platformy Apple — psaný
pro někoho, kdo Xcode skoro nezná. Jak stroj nastavit (Apple účet, Team,
certifikát, `Local.xcconfig`), je v [`development.md`](development.md) §1
a §2; tady se předpokládá, že `apple/scripts/test.sh` prochází a souhrn
má řádek `Podpis: … vývojový profil v aplikaci: ano`.

**Registrace zařízení jen na volném zdroji dat** — třída `free` podle
`shpd-server ds-list` na vývojovém serveru. Registrace i zneplatnění jsou
zápisy do zdroje dat. Na testovacím hostingu (`home.shpd.dev`) se jen
dívá a kliká, zařízení se tam neregistruje.

Co budeš potřebovat:

- adresu vývojového serveru, na které ho vidíš z Macu (`http://<IP>/`;
  iPad a iPhone musí stejnou adresu vidět taky — stejná síť nebo VPN),
- ID volného zdroje dat a přihlášení jeho administrátora,
- přihlášení na testovací hosting.

## 1. Spuštění na Macu

### V Xcode

1. Otevři projekt: v Terminálu v kořeni repa `open apple/Shipard.xcodeproj`
   (nebo Xcode → File → Open… → `apple/Shipard.xcodeproj`).
2. Nahoře uprostřed okna Xcode je **lišta se schématem a cílem**: vlevo
   **Shipard** (schéma), vpravo od něj cíl spuštění. Klikni na cíl a vyber
   **My Mac**.
3. **⌘R** (Product → Run, nebo tlačítko ▶︎ vlevo nahoře). Xcode aplikaci
   sestaví a spustí — objeví se v Docku a otevře okno. Dole v Xcode je
   konzole s výpisy aplikace.
4. Ukončení: **⌘.** v Xcode (Product → Stop, tlačítko ■), nebo ⌘Q
   v aplikaci.

**V Xcode neměň podepisování ani nastavení cíle.** Záložka Signing &
Capabilities ukazuje Team z `Local.xcconfig`; když Xcode nabídne „Fix
Issue“ nebo změnu týmu, nepotvrzuj — zapsalo by se to do
`project.pbxproj`, a nastavení patří jen do `apple/Config/*.xcconfig`
(`apple/CLAUDE.md`). Když podpis nejde, viz
[`troubleshooting.md`](troubleshooting.md).

### Bez Xcode, z Terminálu

```bash
xcodebuild -project apple/Shipard.xcodeproj -scheme Shipard -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath apple/.build/DerivedData \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
open apple/.build/DerivedData/Build/Products/Debug/Shipard.app
```

### Při prvním spuštění

- Aplikace otevře portál testovacího hostingu.
- Při prvním spojení s vývojovým serverem se macOS zeptá na **Místní síť**
  — povol. Když omylem zakážeš: Nastavení systému → Soukromí
  a zabezpečení → Místní síť → Shipard.
- **Nativní Nastavení** (aplikace Shipard, ne Nastavení aplikace ve
  webovém Shipardu): menu Shipard → Settings…, nebo **⌘,**. Nahoře
  O aplikaci (verze a sestavení), ve vývojovém sestavení navíc
  **Vývojový server** a **Identity zařízení**.

### Web Inspector — konzole stránky v aplikaci

Některé kroky jdou nejjistěji z konzole stránky:

1. Safari → Settings → Advanced → zapni **Show features for web
   developers** (jednou).
2. V aplikaci otevři stránku, pak Safari → menu **Develop** → název Macu
   → **Shipard** → stránka. Otevře se Web Inspector, záložka **Console**.

## 2. Testovací hosting: okno, odkazy, nová okna, stahování

Na portálu `home.shpd.dev` (přihlas se, zařízení neregistruj):

| Co | Jak | Má se stát |
|---|---|---|
| Okno | spuštění aplikace | portál hostingu, přihlášení funguje, ⌘N otevře další okno |
| Odkaz mimo povolené originy | v konzoli `location.href = 'https://example.com/'` | otevře se Safari, okno aplikace zůstane na portálu |
| Nové okno z povoleného originu | v konzoli `window.open(location.origin + '/')` | nové okno aplikace; v **jeho** konzoli `typeof window.shipardNative` vrátí `"object"` |
| Nové okno jinam | v konzoli `window.open('https://example.com/')` | otevře se Safari, nové okno aplikace ne |
| Stahování | v konzoli spusť blok níže | panel Uložit, soubor `zkouska.txt` se uloží |

```js
const a = document.createElement('a');
a.href = URL.createObjectURL(new Blob(['zkouška stahování'], { type: 'text/plain' }));
a.download = 'zkouska.txt';
a.click();
```

Stažení přílohy dokladu ve zdroji dat (oddíl 4) je stejná cesta, jen se
skutečným souborem ze serveru.

## 3. Vývojový server v aplikaci

1. Nativní Nastavení (⌘,) → **Vývojový server** → do pole Adresa zadej
   `http://<IP>/_dev/` → **Přidat**.
2. Stejně přidej adresu volného zdroje dat:
   `http://<IP>/<ID zdroje dat>/app/`.
3. U adresy klikni na **Otevřít** — otevře se v okně aplikace.

`https` jde zadat kamkoli, `http` jen na privátní adresu IPv4
a `localhost`. Self-signed https aplikace neřeší; když na vývojovém
serveru https s vlastním certifikátem máš, použij v aplikaci `http://<IP>/`.

## 4. Most a registrace zařízení (Mac)

### Stránka Most

1. Otevři `http://<IP>/_dev/` → v menu dashboardu **Most**.
2. V kartě stavu musí být **most je na stránce** a **nesmí** u toho být
   štítek **simulace**. Výsledek `info` ukáže `platform: "macos"`,
   `dataSource: null` a prázdné `capabilities` — dashboard je stránka mimo
   zdroj dat, to je správně.

### Registrace

1. Otevři volný zdroj dat (`http://<IP>/<ID>/app/`) a přihlas se jako
   administrátor.
2. Ve webovém Shipardu **Nastavení aplikace → Zařízení → Toto zařízení.**
3. Vyplň **Název** (například *Mac vývoj*), **Režim** nech **Osobní**
   a klikni na **Registrovat**. Má přijít „Zařízení je registrované.“
4. **Synchronizovat** → „Zařízení je synchronizované.“
5. **Otevřít záznam zařízení** a zkontroluj: platforma **macOS**, uložení
   klíče **Secure Enclave**, verze aplikace stejná jako v O aplikaci.
6. Nativní Nastavení (⌘,) → **Identity zařízení** → **Obnovit**:
   u adresy zdroje dat je `deviceId`, uložení klíče `secureEnclave`, režim
   `personal`. Zapiš si první znaky `deviceId`.

### Zneplatnění a nová registrace

1. V záznamu zařízení klikni na **Zneplatnit** a potvrď.
2. Zpátky v **Toto zařízení** → **Synchronizovat**: panel řekne, že
   zařízení je zneplatněné (`DEVICE_REVOKED`).
3. Identity zařízení → Obnovit: stará identita zmizela. Po novém načtení
   stránky zdroje dat (⌘R) vznikne identita s **jiným** `deviceId`.
4. Zaregistruj znovu (kroky 3–4 z Registrace): v seznamu Zařízení je nový
   záznam, zneplatněný zůstal v archivu.

### Příloha

V tomtéž zdroji dat otevři doklad s přílohou a stáhni ji — panel Uložit
jako v oddílu 2.

## 5. Vydané sestavení (Release)

Ověří, že vydání nemá ruční adresy ani výjimku ATS. Z Terminálu, ať se
nemění sdílené schéma v repu:

```bash
xcodebuild -project apple/Shipard.xcodeproj -scheme Shipard -configuration Release \
  -destination 'platform=macOS' -derivedDataPath apple/.build/DerivedData \
  -allowProvisioningUpdates build
APP=apple/.build/DerivedData/Build/Products/Release/Shipard.app
plutil -p "$APP/Contents/Info.plist" | grep -i AppTransportSecurity || echo "bez výjimky ATS"
open "$APP"
```

Má se stát: `bez výjimky ATS`; aplikace otevře portál hostingu; v nativním
Nastavení je jen O aplikaci — **Vývojový server** ani **Identity zařízení** tam
nejsou. Release i Debug sdílí bundle ID, a tedy i Keychain a nastavení —
to je v pořádku.

## 6. iPad a iPhone

### Příprava zařízení (jednou)

1. Připoj zařízení kabelem k Macu a odemkni ho. Na dotaz **Důvěřovat
   tomuto počítači?** → Důvěřovat.
2. V Xcode otevři cíl spuštění — zařízení je v seznamu pod iOS Devices.
   Vyber ho. Xcode ho poprvé chvíli připravuje (stav vidíš nahoře v liště).
3. Na zařízení zapni **Režim pro vývojáře**: Nastavení → Soukromí
   a zabezpečení → Režim pro vývojáře → zapnout → restart → po restartu
   potvrdit. Volba se objeví až poté, co zařízení viděl Xcode.

### Spuštění

1. Cíl spuštění = zařízení, **⌘R**. Xcode zařízení při prvním sestavení
   zaregistruje v týmu a aplikaci nainstaluje a spustí.
2. Kdyby zařízení hlásilo nedůvěryhodného vývojáře: Nastavení → Obecné →
   VPN a správa zařízení → vývojářská aplikace → Důvěřovat.
3. Na dotaz na **Místní síť** → povolit.
4. Nativní nabídka je kulaté tlačítko **…** vlevo dole; přetažením ho
   přesuneš do jiného rohu. Na iPadu s klávesnicí funguje i ⌘, a menu
   lišta (tah prstem od horního okraje).
5. Web Inspector: na zařízení Nastavení → Aplikace → Safari → Pokročilé →
   Web Inspector → zapnout; pak na Macu Safari → Develop → název zařízení
   → Shipard → stránka.

Po prvním spuštění kabelem jde zapnout i spouštění přes síť: Xcode →
Window → Devices and Simulators → zařízení → **Connect via network**.

### Co ověřit

Oddíly 3 a 4 stejně jako na Macu (nativní Nastavení přes tlačítko **…**):

- iPad: platforma **iPadOS** (`ipados`), uložení klíče **Secure Enclave**,
- iPhone: platforma **iOS** (`ios`), uložení klíče **Secure Enclave**,
- stahování: místo panelu Uložit list sdílení (Uložit do Souborů).

### Simulátor (rychlá zkouška bez zařízení)

Cíl spuštění = některý iPhone nebo iPad pod iOS Simulators, ⌘R. Simulátor
vidí síť Macu. Uložení klíče je tam **Keychain** (`keychain`) — Secure
Enclave simulátor nemá; to je správně a pro body tasku se nepočítá.

## 7. Co poslat zpátky

Pro každý řádek stačí „ano“, nebo co se stalo jinak (případně snímek
obrazovky). Claude podle toho dorovná stav tasku.

| Bod | Mac | iPad | iPhone |
|---|---|---|---|
| hosting: okno, odkaz ven, nové okno s mostem, stahování | | | |
| vývojový server přes ruční adresu (Debug) | | | |
| Most: skutečný most, ne simulace | | | |
| registrace, synchronizace, platforma, Secure Enclave, verze | | | |
| zneplatnění → `DEVICE_REVOKED`, nové `deviceId`, nová registrace | | | |
| Release bez ručních adres a bez výjimky ATS | | — | — |
