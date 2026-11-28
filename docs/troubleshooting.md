# Když něco nejede

Nejdřív log aplikace — subsystém `app.shipard.client`, kategorie `bridge`
a `device`:

```bash
log stream --predicate 'subsystem == "app.shipard.client"' --level info
```

Ve vývojovém sestavení jde stránku otevřít ve Web Inspectoru (Safari →
Develop).

## Most na stránce chybí (`window.shipardNative` je `undefined`)

Most je jen na **povolených originech** a jen v **hlavním rámci**.

- **Origin není v seznamu.** Hosting: `https://<baseDomain>` a jeho
  subdomény na výchozím portu (`apple/Shipard/Resources/hostings.json`).
  Vývojový server: adresa musí být přidaná v Nastavení → Vývojový server,
  a to se stejným schématem, hostem **i portem**, jaké má stránka
  (`http://10.0.0.5` a `http://10.0.0.5:8080` jsou různé originy).
- **Release ruční adresy nemá.** Vývojový server jde otevřít jen ve
  vývojovém sestavení (Debug).
- **Adresa byla přidaná až po načtení stránky.** Obálka se vkládá při
  načtení — načti stránku znovu.
- **Stránka je v iframe.** Tam most není nikdy.
- Webová aplikace hlásí simulaci mostu místo skutečného: skutečný most má
  přednost; když chybí, platí body výše.

## Volání mostu končí `NOT_SUPPORTED`

- Metoda, kterou tato verze ještě nenabízí (`peripherals.list`,
  `print.submit`, `device.enroll`, `session.*`, `auth.external`).
- `device.register` a `device.sync` **mimo zdroj dat** — například na
  stránce Most ve vývojářském dashboardu (`/_dev/`), kde je
  `info.dataSource` `null`. Vývojový origin bez ID zdroje dat v cestě
  zdroj dat nemá.
- Volání z originu, který přestal být povolený (odebraná ruční adresa) —
  v logu je „Bridge call refused“.

## Panel Toto zařízení hlásí jiný zdroj dat

Webová aplikace porovnává `info.dataSource` s adresou svého API. Rozejde
se to, když stránka běží na ručním vývojovém originu **bez ID zdroje dat
v cestě** (vlastní jméno mapované na zdroj dat) — aplikace tam zdroj dat
nevidí (`dataSource: null`). Otevři zdroj dat adresou s ID:
`http://<IP>/<ID>/app/`.

## „No signing certificate … found“

Sestavení s Teamem nenašlo certifikát **Apple Development** s privátním
klíčem.

- Vytvoř ho: Xcode → Settings → Accounts → Manage Certificates → „+“ →
  Apple Development. **Developer ID na vývoj nestačí.**
- Z příkazové řádky ho smí založit `xcodebuild … -allowProvisioningUpdates`
  (účet musí být přihlášený v Xcode); `apple/scripts/test.sh` přepínač
  předává sám.
- „No profiles for 'app.shipard.client' were found“ je totéž o krok dál:
  chybí vývojový profil nebo Mac není registrovaný v týmu. Sestav
  s `-allowProvisioningUpdates -allowProvisioningDeviceRegistration`,
  nebo jednou Run z Xcode (`development.md` → S Teamem).
- Bez Teamu (prázdný `DEVELOPMENT_TEAM`) se staví ad-hoc a certifikát
  potřeba není.

## Testy Keychainu se přeskakují / `device.register` na Macu vrací `INTERNAL_ERROR`

Zpráva „Device identity cannot be stored … Keychain error -34018“
(`errSecMissingEntitlement`). Keychain chráněný daty se váže na
identifikátor aplikace a ten na macOS přichází jen z **vývojového
profilu**. Sestavení ho nemá ve dvou případech:

- **Bez Teamu** (ad-hoc; čistý klon, CI) — očekávané, testy Keychainu se
  přeskočí. Doplň Team do `apple/Config/Local.xcconfig` a sestav znovu
  (`development.md` → S Teamem).
- **S Teamem, ale bez profilu** — podpis certifikátem sám nestačí.
  `test.sh` to hlásí jako chybu („přeskočen, i když je nastavený Team“)
  a v souhrnu je `vývojový profil v aplikaci: ne`. Sestavení s Teamem má
  nést `Shipard-Team.entitlements` (`keychain-access-groups`), kvůli
  kterému automatické podepisování profil přibalí; když profil nejde
  vytvořit, viz heslo výše.

Kontrola sestavené aplikace — má mít `application-identifier`,
`keychain-access-groups` a přibalený profil:

```bash
codesign -d --entitlements - <cesta>/Shipard.app
ls <cesta>/Shipard.app/Contents/embedded.provisionprofile
```

- V simulátoru iOS Keychain funguje i bez Teamu.
- `info` funguje i bez Keychainu — `deviceId` se drží po dobu běhu —
  takže chyba se ukáže až při registraci.

Stejně končí `device.register`, když v ad-hoc sestavení nejde vytvořit
klíč v Secure Enclave („Device key is not available“).

## V simulátoru je `keyStorage` `keychain`

Simulátor nemá Secure Enclave, klíč je softwarový a uložený v Keychainu.
Je to správně; `secureEnclave` uvidíš na skutečném zařízení a na Macu
s podepsaným sestavením.

## `device.sync` vrací `NOT_REGISTERED`

- Zařízení v tomto zdroji dat ještě nepodepisovalo (nebyla registrace) —
  aplikace se serveru ani neptá.
- Server zařízení nezná (`DEVICE_UNKNOWN`): zdroj dat byl obnoven nebo
  registrace na serveru neproběhla. Identita i klíč zůstávají, stačí
  registrovat znovu.

## `device.sync` vrací `DEVICE_REVOKED`

Administrátor zařízení zneplatnil. Je to konečné: aplikace zahodila
`deviceId` i klíč pro tento zdroj dat a v přehledu Identity zařízení
záznam zmizel. Nová registrace vytvoří nové `deviceId`. Ostatní zdroje
dat se nemění.

## Registrace iPhonu končí chybou serveru

Platformu `ios` server a webová strana znají až po
`shipard:tasks/native-app-prep.md`. Do té doby registrace z iPhonu skončí
validační chybou serveru; iPad (`ipados`) a Mac (`macos`) fungují.

## `NETWORK_ERROR` nebo se stránka nenačte

- **Místní síť.** macOS i iOS se při prvním spojení do místní sítě ptají
  na oprávnění. Když bylo zamítnuto: Nastavení systému → Soukromí
  a zabezpečení → Místní síť → Shipard.
- **ATS.** `http` jde jen ve vývojovém sestavení (výjimka je
  v `Info-Debug.plist`). Release mluví jen `https` s platným certifikátem
  — self-signed https se neřeší, pro vývoj použij `http://<IP>/`.
- **Sandbox (macOS).** Odchozí spojení povoluje entitlement
  `com.apple.security.network.client`; když chybí, nejde nic.
- Časový limit podepsaných volání je 15 s.

## Odkaz se otevřel v prohlížeči místo v aplikaci

Tak to má být u adres mimo povolené originy — i u přihlášení přes
externího poskytovatele identity (Google, GitHub, Entra), dokud není
`auth.external` (task 7). Místní přihlášení a přechod portál ↔ zdroj dat
zůstávají v aplikaci.

## Testy

- **`xcodebuild test` přeskočil testy Keychainu** — v ad-hoc sestavení pro
  macOS je to správně; s Teamem je to chyba (heslo Testy Keychainu se
  přeskakují výše). V simulátoru běží:
  `xcodebuild … -destination 'platform=iOS Simulator,name=iPhone 17' test`.
- **`test.sh` skončil chybou** — souhrn je v
  `apple/.build/test-summary.txt`, úplné výstupy kroků
  v `apple/.build/test-logs/`.
- **Projekt po přidání souboru nejde sestavit** — složky jsou
  synchronizované, soubor stačí uložit na disk. Když nemá být v cíli
  (plist, entitlements), patří do výjimek v `project.pbxproj`.

## Pre-commit zastavil commit

- **Citlivé údaje** — v souboru je řetězec ve tvaru ID zdroje dat nebo
  termín z `.git/sensitive-terms`. V repu smí být jen syntetická ID
  (`test-test-test-test`).
- **Index tasků** — `python3 scripts/tasks-index.py` a přidat
  `tasks/README.md`.
