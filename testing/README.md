# testing — společné pro platformy

Data a pomůcky, které nepatří jedné platformě: fixtures kontraktu, později
falešná tiskárna a vzorové tiskové úlohy. Platformy na `testing/` závisí
(čtou odtud data), `testing/` na žádné platformě ne. Změna tady spouští
testy všech platforem (`shipard:docs/services.md` §11a).

| Adresář | Co v něm je | Od kdy |
|---|---|---|
| [`fixtures/devices/`](fixtures/devices/README.md) | fixtures podpisu zařízení — WebCrypto (kopie z hlavního repa) a CryptoKit, oběma směry | 5a |
| falešná tiskárna, vzorové úlohy a bajty ESC/POS | přijdou s tiskem | 5b |

## Pravidla

- **Zdrojem pravdy je repo, které fixture vyrábí.** Každá fixture nese
  pole `source`; kopie se mění jen novou kopií, ne ruční úpravou.
- **Jen syntetická data.** Žádné reálné zdroje dat, firmy, osoby ani
  klíče, které někdy něco podepisovaly mimo testy. Klíč fixture vzniká
  jen pro ni.
- **Bez kódu platformy.** Generátor fixture z CryptoKitu žije
  v `apple/ShipardKit` (`make-device-fixture`), tady je jen jeho výstup.

## Falešný server

Kontrakt podepsaných volání (`shipard:docs/native-bridge.md` §7) má test
proti falešnému serveru. Na platformě Apple je to `FakeDeviceServer`
v `apple/ShipardKit/Tests/` (`URLProtocol`): vydává jednorázové výzvy
vázané na účel a zařízení, ověřuje podpis a odpovídá obálkou serveru.
Další platforma si napíše vlastní ve svém jazyce; společná jsou data
tady.
