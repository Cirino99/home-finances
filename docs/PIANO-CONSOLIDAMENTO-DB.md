# Piano di sviluppo — Consolidamento del database prima del rilascio

> Nasce da [ANALISI-DB.md](ANALISI-DB.md) § 0. I rimandi `§` puntano a [SPECIFICHE.md](SPECIFICHE.md).
> Stato — 7 dicembre 2026: sviluppo completato, step 1–5. Restano le prove manuali del § 3.1 e, prima del rilascio, togliere `eraseDatabaseOnSchemaChange` (SPECIFICHE § 12).
> Versione 1.0 — 6 dicembre 2026: tutte le decisioni del § 4 sono confermate.

---

## 1. Obiettivo

L'app non è ancora stata rilasciata: non ci sono installazioni né file esportati da proteggere. Le sei migrazioni attuali, dalla `v1` alla `v6`, raccontano la storia dello sviluppo e si possono sostituire con **una sola migrazione iniziale con lo schema finale**, più rigoroso di quello di oggi.

Il codice che esiste solo per i dati delle versioni di sviluppo non serve più, e si toglie.

**Cosa cambia per te:**
- i database di prova e i file `.homefinances` esportati finora non si aprono più;
- si riparte da zero su ogni dispositivo.

**Cosa non cambia:**
- il comportamento dell'app;
- il formato dei file esportati da ora in poi;
- la cifratura.

---

## 2. Decisioni di progetto

### 2.1 Lo schema iniziale

Le tabelle sono quelle di oggi, già nella forma finale:

| Tabella | Differenze rispetto allo schema attuale |
|---|---|
| `account` | Nome unico, senza distinguere maiuscole e minuscole (decisione 8) |
| `category` | Coppia nome + tipo unica, senza distinguere maiuscole e minuscole (decisione 8) |
| `app_metadata` | Nessuna |
| `operation`, `transfer` | `CHECK` sul formato della data (decisione 3) |
| `instrument` | `symbol NOT NULL`; `UNIQUE (symbol, name)` con `COLLATE NOCASE` nella definizione della tabella, al posto dell'indice della `v6` |
| `instrument_price` | `CHECK` sul formato della data |
| `asset` | Nasce come posizione: `instrument_id`, `UNIQUE (account_id, instrument_id)`. Nessuna ricostruzione |
| `asset_trade`, `asset_transfer` | `CHECK` sul formato della data |

**Indici:** quelli di oggi, più quello di copertura per i saldi, `operation(account_id, kind, amount)` (ANALISI-DB P3). Il vecchio `idx_operation_account` diventa inutile e non si crea.

**Valori iniziali di `app_metadata`:** come oggi.

### 2.2 Codice che si toglie

| Cosa | Perché esisteva | Dove |
|---|---|---|
| Migrazioni `v2`–`v6` e `InstrumentMigration` (unione degli asset in strumenti) | Aggiornare i database di sviluppo | `AppDatabase`, `InstrumentMigration.swift`, `InstrumentMigrationTests` |
| Validazione dei file `v1`–`v4` nell'import (tabelle mancanti, asset con nome e prezzo) | Importare file di versioni precedenti | `DatabaseInspector`, test dell'import di file vecchi |
| Simbolo vuoto negli strumenti | Strumenti nati da asset senza simbolo | `Instrument.symbol` e `Asset.symbol` diventano obbligatori (decisione 2) |
| Cifratura all'apertura di un database creato in chiaro (`DatabaseEncryptionMigration`, il segno della migrazione, l'errore di cifratura non completata) | Database creati prima della cifratura | `DatabaseStore`, `DatabaseEncryption.swift`, `AppRoot`, test |
| Sblocco con il vecchio token di Face ID senza chiave (`keyRequired`) e PIN salvato senza chiave avvolta | Installazioni di prima della cifratura | `Security`, `AppRoot`, test (decisione 4) |

**Cosa resta:** l'import di un file in chiaro, perché i file esportati sono in chiaro per scelta (§ 10.2) e vengono cifrati con la chiave del dispositivo prima della sostituzione.

### 2.3 Cosa si prepara per dopo il rilascio

- **Copia prima delle migrazioni** (ANALISI-DB C2): prima di applicare migrazioni in sospeso all'apertura, si copia il database con lo stesso meccanismo delle copie dell'import. Oggi non ci sono migrazioni in sospeso, quindi il codice resta pronto e provato dai test (decisione 5).
- **`eraseDatabaseOnSchemaChange`** (ANALISI-DB C1): decisione 6.
- **Regola scritta in SPECIFICHE § 6.2:** dal rilascio una migrazione rilasciata non si modifica mai. Questo consolidamento è l'unica eccezione, ed è possibile solo perché nessuno ha ancora dati.

### 2.4 Ottimizzazioni incluse (decisione 7)

- **Storico** (ANALISI-DB P1): `ORDER BY … LIMIT` in ognuna delle quattro parti della `UNION ALL`, così ogni parte usa il suo indice sulla data.
- **`PRAGMA optimize`** alla chiusura del database (ANALISI-DB P4).

---

## 3. Piano di sviluppo

Ogni step si chiude con il codice che compila e i test che passano. Compilazione e test li esegui tu. Dopo la tua conferma ti propongo il commit, poi si passa allo step successivo.

| Step | Contenuto | Uscita |
|---|---|---|
| 1 | Schema iniziale unico; via `v2`–`v6`, `InstrumentMigration` e i loro test; `SchemaTests` sul nuovo schema e sui vincoli nuovi | Database nuovo con lo schema finale |
| 2 | Simbolo obbligatorio nei tipi di Core e nelle viste; nomi doppi di conti e categorie rifiutati con un messaggio; import senza i rami per i file vecchi | Test di Core, Persistence e import |
| 3 | Via la cifratura dei database in chiaro all'apertura e lo sblocco senza chiave | Test di sicurezza e di apertura |
| 4 | Copia prima delle migrazioni e ottimizzazioni; `eraseDatabaseOnSchemaChange` resta fino al rilascio | Test della copia e dello Storico |
| 5 | SPECIFICHE (§ 5.7, § 6.2, § 10, § 11), README, note nei piani precedenti, stato del piano | Prove manuali da zero su iPhone, iPad e Mac |

### 3.1 Prove manuali

- **Installazione da zero** su ogni dispositivo: onboarding, valuta, conti, operazioni, asset e strumenti.
- **Export e import** tra due dispositivi con il nuovo schema.
- **Import di un file esportato prima del consolidamento:** deve essere rifiutato con un messaggio chiaro, senza toccare i dati.

### 3.2 Stato

| Step | Stato |
|---|---|
| 1 | Fatto, da provare. Tolti anche i test di import dei file `v1` con tabella `transfer` aggiunta e dei file `v2`, che non hanno più senso; `InstrumentMigrationTests.swift` diventa `SharedInstrumentTests.swift` con i soli test dello strumento condiviso |
| 2 | Fatto. Errore `RepositoryError.nameInUse` con il messaggio negli editor di conti e categorie. Gli aiuti dei test con "Version1" nel nome diventano `RawData` e `makeRawFile`. Un file esportato prima del consolidamento viene rifiutato come "versione più recente": il messaggio non è preciso, ma riguarda solo i tuoi file di prova |
| 3 | Fatto. Un database in chiaro aperto con la chiave non si cifra più: si tratta come dati illeggibili (`keyMismatch`), che si possono solo cancellare; senza chiave, solo nei test, si apre ancora in chiaro. Una voce biometrica senza l'intestazione dell'app è un errore (`corrupted`), non più il vecchio token. Tolti anche `constantTimeEquals` e l'apertura asincrona con le sue attese, che serviva solo alla migrazione |
| 4 | Fatto. La copia prima delle migrazioni va in una cartella a parte, `MigrationBackups`, con le ultime due: "Annulla ultimo import" non deve riportare a uno schema precedente. Se la copia non riesce il database non si apre, e si riprova: mai una migrazione senza copia. Lo Storico chiede a ogni parte al massimo le righe della pagina; `PRAGMA optimize` alla chiusura |
| 5 | Fatto. SPECIFICHE 1.23 (§ 5.5, § 5.7, § 6.2, § 10.4, § 11, § 12) e note nei piani precedenti. Restano le prove manuali del § 3.1 |

---

## 4. Decisioni

| # | Decisione | Scelta | Stato |
|---|---|---|---|
| 1 | Nome della migrazione iniziale | `v1`, come se lo schema fosse nato così | Confermata il 6 dicembre 2026 |
| 2 | Simbolo nei tipi | `String` invece di `String?` in `Instrument` e `Asset` | Confermata il 6 dicembre 2026 |
| 3 | Controlli aggiuntivi nello schema | `CHECK` sul formato delle date e indice di copertura dei saldi | Confermata il 6 dicembre 2026 |
| 4 | Sblocco senza chiave e PIN di prima della cifratura | Si tolgono | Confermata il 6 dicembre 2026 |
| 5 | Copia prima delle migrazioni | Si prepara ora | Confermata il 6 dicembre 2026 |
| 6 | `eraseDatabaseOnSchemaChange` | Resta fino al rilascio; si toglie prima di pubblicare, ed è nella lista di controllo del rilascio (SPECIFICHE § 12) | Confermata il 6 dicembre 2026 |
| 7 | Ottimizzazioni | Storico e `PRAGMA optimize` | Confermata il 6 dicembre 2026 |
| 8 | Nomi doppi di conti e categorie | Vietati: indice unico sul nome dei conti e sulla coppia nome + tipo delle categorie, senza distinguere maiuscole e minuscole, con un messaggio chiaro negli editor | Confermata il 6 dicembre 2026 |
