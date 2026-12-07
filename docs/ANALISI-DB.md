# Analisi del database

> 6 dicembre 2026. Analisi del codice su `develop` dopo `c793218`: schema `v1`–`v6`, repository in `Packages/Persistence`, apertura e migrazioni in `AppDatabase` e `DatabaseStore`.
> Non ci sono misure su dati reali: le valutazioni sulle prestazioni sono stime sulla struttura delle query.

---

## 0. Revisione: l'app non è ancora stata rilasciata

Non esistono installazioni o file esportati di versioni precedenti da proteggere. Questo cambia le priorità.

- **C1** scende a bassa: riguarda solo i dati di prova su questo Mac e sui tuoi dispositivi. Durante lo sviluppo è anzi comodo, perché riparte da zero quando si cambia una migrazione. Va comunque tolto prima del rilascio.
- **C2** resta utile, ma solo dalla prima migrazione dopo il rilascio. Va fatto prima del rilascio, non adesso.
- **C3** sparisce, se si adotta S1.
- **S1 — Consolidare lo schema prima del rilascio (nuovo, consigliato).** Le migrazioni da `v1` a `v6` raccontano la storia dello sviluppo, non dati da salvare. Al loro posto ci sarebbe una sola migrazione iniziale con lo schema finale, già pulito:
  - `instrument.symbol NOT NULL` e un `UNIQUE (symbol, name)` nella tabella (I1 risolto);
  - la tabella `asset` nata come posizione, senza la ricostruzione della `v5`;
  - i `CHECK` sul formato delle date (I3) e l'indice di copertura dei saldi (P3);
  - via il codice che serve solo a dati vecchi:
    - `InstrumentMigration`, cioè l'unione degli asset in strumenti;
    - la validazione dei file `v1`–`v4` nell'import;
    - la cifratura dei database creati prima della cifratura (`DatabaseEncryptionMigration`);
    - lo sblocco con il vecchio token di Face ID senza chiave;
    - i test relativi.

  **Costo:**
  - i database di prova e i file esportati finora non si aprono più: si riparte da zero;
  - con `eraseDatabaseOnSchemaChange` attivo il database di prova si cancella da solo alla prima apertura;
  - un lavoro di qualche ora sui test, senza toccare il comportamento dell'app.

  Va fatto una volta sola, subito prima del rilascio o adesso. Dopo il rilascio non si può più.

Restano validi così come sono P1, P3 e P4 (o dentro S1) e la proposta I1 dell'avviso, che con S1 non serve più.

---

## 1. Cosa è già solido

- **Integrità nello schema:**
  - chiavi esterne con `RESTRICT`, o `CASCADE` solo per i prezzi di uno strumento;
  - `CHECK` su tipi, importi e quantità positivi;
  - divieto di trasferire da un conto a sé stesso;
  - una posizione per strumento in ogni conto;
  - coppia nome + simbolo unica.
- **Indici:** ci sono su tutte le chiavi esterne e sulle date usate per ordinare.
- **Importi esatti:** interi in centesimi, quantità e prezzi a 8 decimali, niente virgola mobile.
- **Scritture:** ogni scrittura è una transazione, e nella stessa transazione si aggiornano i metadati e si ricontrollano le regole che dipendono dai dati (liquidità, quote alla data).
- **Import:** il file è aperto in sola lettura, controllato con `integrity_check` e `foreign_key_check`, confrontato con lo schema di riferimento. Se il database importato non si apre, quello di prima viene ripristinato.
- **Cifratura e modalità WAL:** il database è cifrato con SQLCipher e usa la modalità WAL con `DatabasePool`, quindi le letture non bloccano le scritture.

---

## 2. Punti critici

| # | Pr. | Problema | Dove | Proposta |
|---|---|---|---|---|
| C1 | **Alta** | **`eraseDatabaseOnSchemaChange` attivo nelle build di debug.** Se lo schema prodotto dalle migrazioni già applicate non coincide più con quello del file, GRDB **cancella tutto il database** senza chiedere. Basta modificare per errore una migrazione rilasciata, o una differenza nel modo in cui SQLite salva lo schema. Le build fatte da Xcode sono di debug: sul telefono con i dati veri il rischio è reale. | [AppDatabase.swift:247](../Packages/Persistence/AppDatabase.swift) | Toglierlo. In alternativa, limitarlo ai test e al simulatore, mai a un dispositivo. |
| C2 | **Alta** | **Nessuna copia del database prima di una migrazione di schema.** La `v5` ricrea la tabella `asset` e unisce dati. Verifica liquidità e quote, ma se un errore passasse la verifica (nomi, prezzi, unione di strumenti) non ci sarebbe modo di tornare indietro. Le copie di sicurezza esistono solo per l'import. | `AppDatabase.open`, `DatabaseStore` | Prima di applicare migrazioni in sospeso, copiare il file con le stesse copie di sicurezza dell'import, cifrate allo stesso modo. Si tiene l'ultima copia. |
| C3 | **Media** | **La `v5` usa codice vivo dell'app:** `AssetTrade(row:)`, `AssetTransfer(row:)`, `AssetPortfolio`, `InstrumentPricing`, `Timestamp`. Una migrazione deve dare sempre lo stesso risultato. Se domani cambiano queste regole o questi tipi, un dispositivo o un file esportato ancora alla `v4` verrà migrato in modo diverso, o non verrà migrato affatto, e l'import fallirà. | [InstrumentMigration.swift](../Packages/Persistence/InstrumentMigration.swift) | Congelare la migrazione: copiare in `InstrumentMigration` le poche righe di logica che usa (lettura delle righe, prezzo del giorno, ripercorso delle quote), senza dipendere da Core. |

---

## 3. Integrità dei dati

| # | Pr. | Osservazione | Proposta |
|---|---|---|---|
| I1 | Media | **Il simbolo obbligatorio è una regola dell'app, non del database.** La colonna `symbol` accetta `NULL` per gli strumenti nati da asset senza simbolo. L'indice unico sulla coppia non vale per i `NULL`: due strumenti senza simbolo con lo stesso nome restano possibili. | Quando non ci saranno più strumenti senza simbolo, una migrazione che renda la colonna obbligatoria (`NOT NULL`). Intanto l'anagrafica può segnalarli: "Simbolo mancante". |
| I2 | Bassa | **Valuta ripetuta in ogni riga:** `operation.currency`, `transfer.currency` e `instrument.currency` ripetono la valuta del conto. Solo il repository garantisce che coincidano. Con una sola valuta per l'app (§ 6.1) non è un problema oggi. | Nessuna modifica ora. Se un giorno arriveranno più valute, sarà da ripensare con un piano. |
| I3 | Bassa | **Date senza controllo di formato:** date e istanti sono testo senza `CHECK`. Il repository li scrive sempre nel formato giusto, e l'import rilegge ogni riga. | Facoltativo: `CHECK (date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]')` nelle tabelle dei movimenti, con una migrazione. |
| I4 | Bassa | **Nomi doppi ammessi:** due conti o due categorie con lo stesso nome sono possibili. Non rompe nulla, ma confonde negli elenchi e nei filtri. | Decidere se vietarli, nell'app oppure con un indice unico. |

---

## 4. Prestazioni

Per un archivio personale (migliaia di movimenti) oggi nulla è lento. Questi sono i punti che crescono con la storia.

| # | Pr. | Osservazione | Proposta |
|---|---|---|---|
| P1 | Media | **Lo Storico rilegge sempre tutto.** Le pagine si caricano con `LIMIT pagine × 100` dalla prima riga. La `UNION ALL` di operazioni, trasferimenti, acquisti e trasferimenti di asset viene composta per intero, ordinata in una tabella temporanea e solo dopo tagliata. A ogni scrittura l'osservazione rifà tutto. | Mettere `ORDER BY date DESC, created_at DESC, id DESC LIMIT ?` in ognuna delle quattro parti: così ogni parte usa il suo indice sulla data e si ordinano al massimo 4 × limite righe. |
| P2 | Media | **Le posizioni degli asset si ricalcolano da zero a ogni lettura.** Saldi, posizioni e anagrafica ripercorrono in Swift tutti gli acquisti, le vendite e i trasferimenti, e lo fa ogni osservazione aperta (Home, Conti, dettagli) a ogni scrittura. Il costo cresce con il numero di movimenti di asset. | Per ora va bene così. Se servirà, si calcolerà il ripercorso una sola volta per scrittura e lo si condividerà tra le osservazioni. Non conviene salvare le posizioni nel database: sarebbero dati derivati da tenere allineati. |
| P3 | Bassa | **Saldi per conto:** ogni conto somma entrate e uscite con un indice sul solo `account_id`, poi legge le righe per filtrare il tipo. | Indice di copertura `operation(account_id, kind, amount)`: la somma si fa solo sull'indice. |
| P4 | Bassa | **Statistiche del database mai aggiornate:** SQLite non esegue mai `PRAGMA optimize`, quindi chi pianifica le query non ha statistiche aggiornate sugli indici. | `PRAGMA optimize` alla chiusura del database: costa pochissimo. |
| P5 | Bassa | **Ricerca senza indice:** usa `LIKE '%testo%'` su note e nomi e scorre tutte le righe. | Va bene fino a decine di migliaia di righe. Oltre, un indice testuale FTS5. Non serve ora. |

---

### 4.1 Misure

`PerformanceTests` (in `Packages/Tests/PersistenceTests`) misura questi punti con dieci anni di dati; si attiva con `HF_PERFORMANCE=1`. I tempi vanno riportati qui quando si eseguono, con la macchina su cui sono stati presi.

**7 dicembre 2026, Mac mini M6**, database cifrato su file con 50.000 operazioni, 5.000 trasferimenti e 5.000 movimenti di asset:

| Misura | Tempo |
|---|---|
| Storico, prima pagina | 6,0 ms |
| Storico, 20 pagine caricate | 57,4 ms |
| Storico, filtro per conto | 19,9 ms |
| Storico, filtro Investimenti | 4,4 ms |
| Storico, ricerca nella nota | **146,5 ms** |
| Storico, un mese | 3,7 ms |
| Saldi e patrimonio dei conti | 51,9 ms |
| Posizioni di tutti gli asset (P2) | 43,9 ms |
| Anagrafica degli strumenti | 45,1 ms |
| Totali di un mese / mesi di un anno / per anno | 1,9 / 14,2 / 20,5 ms |
| Nuova operazione | 1,2 ms |
| Nuovo movimento di asset, con il ripercorso di tutti i movimenti | 44,7 ms |

**Lettura:**
- Tutto resta molto sotto i limiti. Il Mac mini M6 è tra le macchine più veloci su cui girerà l'app: un iPhone recente dovrebbe avvicinarsi a questi tempi, uno di qualche anno fa può arrivare a 3–4 volte.
- **Ricerca (P5) è il punto più lento:** circa 150 ms qui, fino a 400–600 ms stimati su un iPhone meno recente. Lo Storico la rilancia a ogni lettera, senza attesa, quindi scrivere una parola richiede una ricerca per ogni carattere. Rimedio adottato il 7 dicembre 2026: la ricerca parte 300 ms dopo l'ultima lettera. Un indice testuale FTS5 servirebbe solo con molti più dati.
- **Posizioni degli asset (P2):** circa 45 ms, ripetuti da ogni schermata aperta a ogni scrittura. Con 5.000 movimenti di asset non è un problema; cresce in modo lineare.
- La paginazione dello Storico (P1) funziona: 20 pagine costano meno di 60 ms.

## 5. Proposta

In ordine di importanza:

1. **C1:** togliere `eraseDatabaseOnSchemaChange`. Una riga, e protegge subito i dati.
2. **C2:** copia di sicurezza prima delle migrazioni di schema.
3. **C3:** congelare la `v5`, con i test della migrazione invariati a garanzia.
4. **P1 + P3 + P4:** ottimizzazioni dello Storico e dei saldi, con l'indice nuovo in una migrazione `v7` e `PRAGMA optimize` alla chiusura.
5. **I1:** avviso "Simbolo mancante" nell'anagrafica. Il vincolo `NOT NULL` arriverà più avanti, con una migrazione dedicata.

I punti I2, I3, I4, P2 e P5 restano annotati: non richiedono interventi ora.
