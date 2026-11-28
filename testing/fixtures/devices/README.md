# Fixtures podpisu zařízení

Klíč ECDSA P-256 a podpisy řetězce `shipard-device-v1|<účel>|<deviceId>|<výzva>`
(kontrakt `shipard:docs/native-bridge.md` §7.1). Hlídají, že aplikace
a server skládají tentýž řetězec a rozumí si ve formátu veřejného klíče
(SPKI DER v base64) i podpisu (DER v base64) — **oběma směry** (#177 U48).

| Soubor | Kdo ji vyrábí | Kdo ji ověřuje |
|---|---|---|
| `webcrypto-es256.json` | hlavní repo — `shipard:tests/Fixtures/Devices/generate-webcrypto-fixture.mjs` (WebCrypto, stejná funkce jako simulace mostu) | server (`DeviceKeyTest`) a aplikace (`FixtureTests`) |
| `cryptokit-es256.json` | toto repo — `apple/ShipardKit` cíl `make-device-fixture` (CryptoKit, týž `DeviceSigner` jako aplikace) | aplikace (`FixtureTests`) a server (`DeviceKeyTest`, po `shipard:tasks/native-app-fixture.md`) |

## Pravidla

- **Zdrojem pravdy je repo, které fixture vyrábí.** Odkud fixture je, říká
  její pole `source`.
- **Kopie se mění jen novou kopií.** `webcrypto-es256.json` je tu kopie
  `shipard:tests/Fixtures/Devices/webcrypto-es256.json` beze změny; ručně
  se neupravuje. Novou kopii udělá
  `cp .cache/shipard/tests/Fixtures/Devices/webcrypto-es256.json testing/fixtures/devices/`
  po `scripts/shipard-ref.sh`.
- **Fixture se generuje jednou a commituje.** Nový běh generátoru dá jiný
  klíč i podpisy — bez důvodu ji nepřegenerovávej, kopie v hlavním repu by
  se s ní rozešla.

## Tvar

```json
{
  "source": "kdo a čím fixture vyrobil",
  "algorithm": "ES256",
  "deviceId": "UUID zařízení",
  "publicKey": "veřejný klíč, SPKI DER v base64",
  "signatures": [
    { "purpose": "účel výzvy", "challenge": "výzva", "signingString": "podepsaný řetězec", "signature": "podpis, DER v base64" }
  ]
}
```

Podpisů je víc: DER kóduje čísla `r` a `s` proměnnou délkou, jediný vzorek
by nepokryl všechny tvary. Fixture z WebCrypto má čtyři kola účelů
`register`, `self` a `peripherals`, fixture z CryptoKitu čtyři kola účelů
`register`, `self`, `peripherals` a `printer-profiles`.

## Nová fixture z CryptoKitu

```bash
cd apple/ShipardKit
swift run make-device-fixture > ../../testing/fixtures/devices/cryptokit-es256.json
```

Klíč je softwarový (`P256.Signing.PrivateKey`); kódování veřejného klíče
i podpisu je stejné jako u klíče ze Secure Enclave.
