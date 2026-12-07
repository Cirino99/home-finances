# Lista di controllo del primo rilascio

> 7 dicembre 2026. Raccoglie tutto ciò che manca prima di pubblicare la versione 1.0: decisioni, codice, documenti, prove e App Store. I rimandi `§` puntano a [SPECIFICHE.md](SPECIFICHE.md).
> Si spunta man mano, aggiungendo la data e, per le prove, il dispositivo.

---

## 1. Decisioni da chiudere

- [ ] **Valuta:** una sola valuta per tutta l'app, scelta al primo avvio (§ 6.1, § 14 n. 2). Confermare e togliere il **[DA CONFERMARE]**.
- [ ] **Multi-finestra su Mac:** una sola finestra principale in v1 (§ 7.4, § 14 n. 4). Confermare e togliere il **[DA CONFERMARE]**.
- [ ] **Lingue:** solo italiano, oppure anche inglese. Per l'inglese:
  - raccogliere nel catalogo i testi dei pacchetti, che Xcode non estrae da solo (§ 9);
  - tradurli;
  - provare l'app in inglese.

## 2. Codice

- [ ] **Togliere `eraseDatabaseOnSchemaChange`** da `AppDatabase.migrator` (§ 12, PIANO-CONSOLIDAMENTO-DB decisione 6). Dopo il rilascio un cambio di schema non deve mai cancellare dati.
- [ ] **Versione `1.0`** (`MARKETING_VERSION`, oggi `0.1`) e numero di build (`CURRENT_PROJECT_VERSION`), nelle configurazioni Debug e Release.
- [ ] **Privacy manifest** (`HomeFinances/Resources/PrivacyInfo.xcprivacy`):
  - `UserDefaults` è già dichiarato;
  - verificare se `clock_gettime_nsec_np(CLOCK_MONOTONIC)`, usato per l'attesa dopo i PIN errati (`PasscodeService`), rientra tra le API con motivazione obbligatoria ("tempo dall'avvio del sistema"). Se sì, aggiungere la categoria con la motivazione corretta;
  - verificare se SQLCipher e GRDB richiedono un loro manifest.
- [ ] **Rilettura dei testi visibili:** errori, avvisi, conferme, stati vuoti. Devono essere in italiano corretto e coerenti tra loro.

## 3. Documenti

- [ ] **[PIANO-CIFRATURA.md](PIANO-CIFRATURA.md) § 4.6:** togliere o segnare come superate le prove sull'aggiornamento da una versione senza cifratura, che dopo il consolidamento non esistono più.
- [ ] **SPECIFICHE:** nuova versione per il rilascio; § 12 aggiornato con le voci di questa lista ormai fatte.
- [ ] **README:** funzioni e limiti controllati rispetto alla versione che si pubblica.

## 4. Prove manuali

Da fare con build **Debug** e poi **Release**:
- su un **iPhone vero**, perché il simulatore non ha il Secure Enclave né il controllo della firma dei framework;
- su un **iPad**;
- su un **Mac**.

Per ognuna si annotano data e dispositivo.

- [ ] **Installazione da zero:** onboarding, valuta, PIN, Face ID o Touch ID, conti, categorie, operazioni ([PIANO-CONSOLIDAMENTO-DB § 3.1](PIANO-CONSOLIDAMENTO-DB.md)).
- [ ] **Cifratura e blocco** ([PIANO-CIFRATURA § 4.6](PIANO-CIFRATURA.md)), le prove ancora valide:
  - sblocco con PIN e con biometria;
  - blocco automatico e privacy nello switcher;
  - cambio PIN;
  - PIN dimenticato con e senza dati;
  - dati di un altro dispositivo.
- [ ] **Export e import:**
  - export con e senza password;
  - import su un altro dispositivo;
  - "Annulla ultimo import";
  - un file esportato prima del consolidamento deve essere rifiutato (§ 10, § 11).
- [ ] **Conti e trasferimenti:** prove del § 11.
- [ ] **Asset:** prove di [PIANO-ASSET § 3.2 e § 5.5.1](PIANO-ASSET.md).
- [ ] **Anagrafica degli strumenti:** prove di [PIANO-ANAGRAFICA-ASSET § 3.1](PIANO-ANAGRAFICA-ASSET.md).
- [ ] **Coerenza grafica:** prove di [PIANO-GRAFICA § 3.1](PIANO-GRAFICA.md), in chiaro e in scuro, con le dimensioni di accessibilità e con VoiceOver.
- [ ] **Mac:**
  - menu e scorciatoie;
  - finestra Impostazioni;
  - finestra ridimensionata al minimo;
  - blocco con ⌃⌘L.
- [ ] **iPad:** orientamento verticale e orizzontale, Split View, Stage Manager, tastiera esterna.
- [ ] **Facoltativo:** `PerformanceTests` su un iPhone (`HF_PERFORMANCE=1`), con i tempi riportati in [ANALISI-DB § 4.1](ANALISI-DB.md).

## 5. Pubblicazione

- [ ] **Export compliance** ([PIANO-CIFRATURA § 4.5](PIANO-CIFRATURA.md)):
  - rileggere le regole di Apple e il questionario di App Store Connect;
  - confermare `ITSAppUsesNonExemptEncryption = NO`, oppure passare a `YES` con la documentazione richiesta.

  Non è una valutazione legale: in caso di dubbio serve un parere esperto.
- [ ] **Licenze:** in Impostazioni › Licenze i testi devono corrispondere alle versioni in uso di SQLCipher e GRDB.
- [ ] **Icona:** tutte le misure richieste, per iOS e per Mac, senza avvisi in Xcode.
- [ ] **App Store Connect:**
  - [ ] nome, sottotitolo, descrizione, parole chiave;
  - [ ] screenshot per iPhone, iPad e Mac;
  - [ ] URL della privacy policy, obbligatorio anche senza raccolta di dati;
  - [ ] URL di supporto;
  - [ ] "Privacy dell'app": nessun dato raccolto;
  - [ ] classificazione per età;
  - [ ] categoria (Finanza) e prezzo.
- [ ] **TestFlight:** build Release caricata e provata su almeno un dispositivo che non sia quello di sviluppo.
- [ ] **Invio alla revisione.**

## 6. Ramo e versione

- [ ] **Merge** di `develop` su `main`, a prove finite.
- [ ] **Tag** `v1.0` sul commit pubblicato.
- [ ] **Dopo il rilascio:** nessuna modifica alla migrazione `v1`. Ogni cambiamento allo schema va fatto con una migrazione nuova (§ 6.2).
