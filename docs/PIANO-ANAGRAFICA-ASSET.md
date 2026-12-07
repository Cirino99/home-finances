# Piano di sviluppo — Anagrafica degli asset

> Evoluzione degli asset nei conti ([PIANO-ASSET.md](PIANO-ASSET.md)). Le specifiche di riferimento sono in [SPECIFICHE.md](SPECIFICHE.md): i rimandi `§` puntano lì.
> Stato — 6 dicembre 2026: sviluppo completato, step 1–6 (§ 3.2). Restano le prove manuali del § 3.1.
> Versione 1.0 — 6 dicembre 2026: tutte le decisioni del § 4 sono confermate.
> Nota — 7 dicembre 2026: le migrazioni `v5` e `v6` e l'unione dei dati esistenti (§ 2.3) sono confluite nell'unica migrazione iniziale, con il simbolo `NOT NULL` ([PIANO-CONSOLIDAMENTO-DB.md](PIANO-CONSOLIDAMENTO-DB.md)). Le parti sulla migrazione restano come storia.

---

## 1. Obiettivo

Oggi ogni asset appartiene a un solo conto e porta con sé nome, simbolo, tipo e prezzo attuale: lo stesso ETF su due conti sono due righe indipendenti, con due prezzi da aggiornare.

L'obiettivo è una struttura più solida per il lungo periodo:

- **Anagrafica degli strumenti:** una tabella con tutti gli strumenti (VWCE, BTC, …), ognuno una volta sola, con nome, simbolo, tipo e prezzi.
- **Posizioni nei conti:** la tabella `asset` resta, ma diventa la posizione di uno strumento in un conto. Ha solo ciò che riguarda il conto, cioè archiviazione e ordine, e al massimo una posizione per strumento in ogni conto.
- **Un solo posto per i prezzi:** si aggiorna il prezzo di uno strumento una volta, e vale per tutti i conti che lo hanno.
- **Vista per strumento:** quantità, valore e prezzo medio complessivi di uno strumento su tutti i conti.

**Cosa non cambia:**
- i calcoli: costo medio, liquidità, profitto e perdita;
- movimenti e trasferimenti, che restano legati alla posizione;
- lo Storico, la Home e il CSV.

---

## 2. Decisioni di progetto

### 2.1 I tre livelli

| Livello | Esempio | Tabella | Contenuto |
|---|---|---|---|
| Strumento | VWCE | `instrument` (nuova) | Nome, simbolo, tipo, valuta, archiviazione |
| Prezzo | VWCE a 112,40 € il 5 dicembre | `instrument_price` (nuova, decisione 2) | Strumento, data, prezzo, origine |
| Posizione | VWCE nel conto Broker | `asset` (cambia) | Conto, strumento, archiviazione, ordine |
| Movimento | Acquisto di 10 VWCE | `asset_trade`, `asset_transfer` (invariate) | Legati alla posizione, come oggi |

**Perché tenere la posizione (opzione A) invece di legare i movimenti a conto e strumento (opzione B):** la posizione ha dati suoi, cioè l'archiviazione e l'ordine nel conto, e con B andrebbero comunque salvati in una tabella equivalente. I movimenti restano legati a una sola chiave e le tabelle `asset_trade` e `asset_transfer` non cambiano.

### 2.2 Modello dati

Migrazione `v5`. Le migrazioni da `v1` a `v4` non si toccano (§ 6.2).

```sql
CREATE TABLE instrument (
    id           TEXT PRIMARY KEY NOT NULL,
    name         TEXT NOT NULL,
    symbol       TEXT,                    -- ticker, facoltativo
    kind         TEXT NOT NULL CHECK (kind IN ('stock','etf','bond','crypto','commodity','other')),
    currency     TEXT NOT NULL,           -- quella dell'app (§ 6.1)
    is_archived  INTEGER NOT NULL DEFAULT 0,
    created_at   TEXT NOT NULL,
    updated_at   TEXT NOT NULL
);
-- Uno strumento per simbolo, senza distinguere maiuscole e minuscole (decisione 1).
CREATE UNIQUE INDEX idx_instrument_symbol ON instrument(symbol COLLATE NOCASE) WHERE symbol IS NOT NULL;
-- Dalla `v6` (decisione 8) l'indice è sulla coppia:
-- CREATE UNIQUE INDEX idx_instrument_identity ON instrument(symbol COLLATE NOCASE, name COLLATE NOCASE);

CREATE TABLE instrument_price (
    instrument_id  TEXT NOT NULL REFERENCES instrument(id) ON DELETE CASCADE,
    date           TEXT NOT NULL,         -- YYYY-MM-DD
    price          INTEGER NOT NULL CHECK (price >= 0),  -- per unità, scala 10^8
    source         TEXT NOT NULL CHECK (source IN ('manual','trade')),
    updated_at     TEXT NOT NULL,
    PRIMARY KEY (instrument_id, date)     -- un prezzo per giorno
);

-- asset diventa la posizione: nome, simbolo, tipo, valuta e prezzo passano allo strumento.
CREATE TABLE asset (
    id             TEXT PRIMARY KEY NOT NULL,
    account_id     TEXT NOT NULL REFERENCES account(id) ON DELETE RESTRICT,
    instrument_id  TEXT NOT NULL REFERENCES instrument(id) ON DELETE RESTRICT,
    is_archived    INTEGER NOT NULL DEFAULT 0,
    sort_order     INTEGER NOT NULL DEFAULT 0,
    created_at     TEXT NOT NULL,
    updated_at     TEXT NOT NULL,
    UNIQUE (account_id, instrument_id)    -- una posizione per strumento in ogni conto
);
```

- **Tabella `asset` ricreata:** SQLite non toglie colonne con vincoli né aggiunge `UNIQUE` a una tabella esistente. La migrazione crea la tabella nuova, copia i dati, cancella la vecchia e rinomina, con `PRAGMA foreign_keys` disattivato durante il passaggio e `foreign_key_check` alla fine, come raccomanda SQLite.
- **Prezzo attuale:** l'ultimo prezzo dello strumento per data. Non si salva a parte, così non può contraddire lo storico.
- **Trasferimenti tra posizioni dello stesso strumento:** il controllo sta nel repository, nella stessa transazione della scrittura, come gli altri controlli degli asset. Un trigger del database è un'alternativa (decisione 7).
- **Nomi:** la tabella `asset` e il tipo `Asset` nel codice restano per la posizione. Si aggiungono `Instrument` e `InstrumentPrice` (decisione 4).

### 2.3 Migrazione dei dati esistenti (decisione 1)

Per ogni asset di oggi la `v5` sceglie lo strumento, poi fa due unioni.

**1. Raggruppamento in strumenti:**
- stesso simbolo, senza distinguere maiuscole e minuscole → stesso strumento;
- senza simbolo, stesso nome senza distinguere maiuscole e minuscole → stesso strumento;
- nome, simbolo e tipo dello strumento vengono dall'asset del gruppo aggiornato più di recente.

**2. Prezzi:**
- il prezzo attuale di ogni asset del gruppo diventa una riga di `instrument_price` con `source = 'manual'`;
- se due asset hanno un prezzo nello stesso giorno, vale quello aggiornato più di recente.

**3. Due asset dello stesso strumento nello stesso conto diventano una sola posizione:**
- movimenti e trasferimenti passano alla posizione rimasta;
- la quantità è la somma e il prezzo medio diventa quello complessivo, che è il risultato corretto;
- nessuna vendita può risultare oltre il posseduto, perché le quote possedute possono solo crescere;
- archiviazione e ordine vengono dalla posizione rimasta.

Due asset nello stesso conto non possono avere trasferimenti tra loro: il repository li vieta già oggi.

**4. Verifica finale:** la migrazione ricalcola le posizioni con `AssetPortfolio` e controlla che la liquidità di ogni conto non sia cambiata. Se qualcosa non torna, la migrazione fallisce e il database resta com'era, come ogni migrazione GRDB.

### 2.4 Prezzi (decisioni 2 e 3)

- **Prezzo inserito a mano:** una riga di `instrument_price` con `source = 'manual'`. Nello stesso giorno sostituisce la precedente.
- **Dopo un acquisto o una vendita:** il prezzo del movimento diventa un prezzo dello strumento per quel giorno con `source = 'trade'`, come la regola di oggi (PIANO-ASSET, decisione 11). Un prezzo manuale dello stesso giorno ha la precedenza.
- **Prezzo attuale:** l'ultimo per data.
- **Modifica o eliminazione di un movimento:** il suo prezzo `trade` si aggiorna o sparisce. Se in quel giorno c'era un prezzo manuale, quello resta.
- **Storico dei prezzi:** nel dettaglio dello strumento, l'elenco dei prezzi con data e origine. Si può eliminare un prezzo manuale. Grafici dell'andamento esclusi: si potranno aggiungere dopo, perché i dati ci sono.

### 2.5 Dove si vede (decisione 5)

```
Conti
├── Card del patrimonio
├── Conti attivi
├── Riga "Strumenti" → Anagrafica            ← nuova
└── Dettaglio conto → sezione Asset → Dettaglio asset (la posizione)

Anagrafica (Strumenti)
├── Elenco degli strumenti: icona del tipo, nome e simbolo, prezzo attuale con la data,
│   quantità e valore su tutti i conti
├── Toolbar: "+" Nuovo strumento
└── Dettaglio strumento
     ├── Testata: valore totale, profitto/perdita complessivi
     ├── Prezzo attuale e "Aggiorna prezzo"
     ├── Posizioni nei conti → Dettaglio asset
     ├── Storico dei prezzi
     └── Menu "Altro": Modifica, Archivia o Elimina (solo se non è mai stato usato)
```

- **Dettaglio asset (posizione):** come oggi. Il prezzo attuale e "Aggiorna prezzo" agiscono sullo strumento, e una nota lo dice: "Vale per tutti i conti con VWCE". "Modifica" porta allo strumento.
- **Righe degli asset nei conti, Storico e Home:** invariate. Nome e simbolo vengono dallo strumento.

### 2.6 Editor

- **Compra e Aggiungi asset posseduto:**
  - si sceglie lo strumento: prima le posizioni del conto, poi gli altri strumenti dell'anagrafica, poi "Nuovo strumento";
  - se il conto non ha ancora una posizione per lo strumento scelto, viene creata nella stessa transazione.
- **Nuovo strumento:**
  - nome, simbolo facoltativo, tipo;
  - un simbolo già usato viene rifiutato con un messaggio che indica lo strumento che lo usa.
- **Trasferimento di asset:**
  - la destinazione è sempre la posizione dello stesso strumento nel conto scelto, creata se non c'è;
  - spariscono il `Picker` dell'asset di destinazione e "Nuovo asset" (copia).
- **Modifica asset → Modifica strumento:** nome, simbolo e tipo valgono per tutti i conti.

### 2.7 Archiviazione e cancellazione

- **Strumento:**
  - mai usato da una posizione: si cancella;
  - altrimenti: si archivia, e non compare più tra quelli proposti per un acquisto.
- **Posizione:** come oggi l'asset. Senza movimenti si cancella; con movimenti si archivia nel conto.
- **Conto:** nessun cambiamento.

### 2.8 Export e import

- Un file `.homefinances` con le migrazioni fino alla `v4` si importa e viene migrato dalla `v5`, che unisce i dati con le regole del § 2.3.
- Un file `v5` su un'app che arriva alla `v4` viene rifiutato come "versione più recente" (§ 10.4).
- La validazione dell'import controlla anche:
  - strumenti esistenti;
  - simboli unici;
  - una posizione per strumento e conto;
  - prezzi non negativi.
- **CSV:** invariato. Nome e simbolo vengono dallo strumento.

### 2.9 Fuori scope

- Prezzi scaricati dalla rete (§ 2, § 13).
- Grafici dell'andamento dei prezzi e del portafoglio: lo storico li rende possibili in seguito.
- Strumenti in valute diverse da quella dell'app.
- Unire o dividere strumenti a mano dopo la migrazione.

---

## 3. Piano di sviluppo

Ogni step si chiude con il codice che compila e i test che passano. Compilazione e test li esegui tu. Dopo la tua conferma ti propongo il commit, poi si passa allo step successivo.

| Step | Contenuto | Uscita |
|---|---|---|
| 1 | Core, solo aggiunte: `Instrument`, `InstrumentPrice`, `InstrumentDraft`, `InstrumentError`, regole dei prezzi (`InstrumentPricing`), `InstrumentSummary`, protocollo `InstrumentRepository` | Modelli e test di Core; nient'altro cambia |
| 2 | Migrazione `v5` con unione dei dati (§ 2.3) e, insieme, tutta la persistenza degli asset: `Asset` prende lo strumento, letture con la join, prezzi dallo storico, prezzo dei movimenti, posizione creata all'acquisto e al trasferimento. Movimenti, Storico, ricerca e CSV leggono nome e simbolo dallo strumento | L'app funziona come prima, con i dati nella struttura nuova. Test della migrazione e della persistenza |
| 3 | `InstrumentRepository` in GRDB: anagrafica, prezzi manuali, archiviazione, unicità del simbolo | Test della persistenza |
| 4 | Anagrafica: elenco degli strumenti, dettaglio, prezzi, nuovo strumento, archiviazione | Schermata nuova nel tab Conti |
| 5 | Editor: compra e asset posseduto con la scelta dello strumento; trasferimento senza la scelta della destinazione; modifica dello strumento | Test dei modelli degli editor |
| 6 | Import e validazione `v5`; SPECIFICHE, README e stato del piano | Prove manuali |

Migrazione e persistenza stanno nello stesso step: dopo la `v5` la tabella `asset` non ha più nome, simbolo e prezzo, e le letture di oggi non funzionerebbero. Separandole, tra i due step l'app non andrebbe.

### 3.1 Test previsti

- **Migrazione:**
  - due conti con VWCE → uno strumento e due posizioni;
  - stesso simbolo scritto in modi diversi → uno strumento;
  - due asset senza simbolo con lo stesso nome → uno strumento;
  - due asset dello stesso strumento nello stesso conto → una posizione, con quantità e prezzo medio complessivi;
  - prezzi in date diverse → storico; nello stesso giorno → il più recente;
  - liquidità e totali dei mesi uguali prima e dopo;
  - un database `v4` vuoto migra senza errori.
- **Repository:**
  - simbolo duplicato rifiutato;
  - prezzo manuale e prezzo da movimento nello stesso giorno;
  - modifica ed eliminazione di un movimento con il suo prezzo;
  - posizione creata dal primo acquisto e dal trasferimento;
  - strumento usato non cancellabile.
- **Prove manuali:**
  - import di un file esportato prima della `v5`;
  - aggiornamento del prezzo di uno strumento presente su due conti;
  - Storico e Home invariati.

### 3.2 Stato

| Step | Stato |
|---|---|
| 1 | Fatto |
| 2 | Fatto. Comprende anche la validazione dell'import (anticipata dallo step 6, perché le letture degli asset cambiano), e nell'editor del trasferimento la destinazione limitata allo stesso strumento. I trasferimenti di prima della `v5` tra asset diversi restano validi |
| 3 | Fatto. La valuta di uno strumento creato dall'anagrafica è quella del primo conto, come nelle Impostazioni. Un prezzo che viene da un movimento non si toglie a mano: si toglie solo un prezzo manuale |
| 4 | Fatto. "Nuovo strumento" è un pulsante in cima all'elenco e non un secondo "+" nella toolbar, che su iPad e Mac avrebbe affiancato quello dell'elenco dei conti. Le posizioni nel dettaglio dello strumento aprono il dettaglio dell'asset |
| 5 | Fatto. "Nuovo strumento" con un simbolo o un nome già nell'anagrafica non viene rifiutato: l'editor avvisa che si userà quello esistente. Tolti `AssetEditorView`, `AssetPriceView` e le richieste `editAsset` e `updatePrice`: nel dettaglio dell'asset "Modifica strumento" e "Aggiorna prezzo" aprono gli editor dello strumento |
| 5bis | Fatto. Decisione 8: nome e simbolo obbligatori e unici insieme, con la migrazione `v6`. Un nuovo strumento con nome e simbolo già presenti riusa quello esistente; nell'anagrafica è rifiutato. Nei moduli tornano i segnaposto di esempio |
| 6 | Fatto, da provare. SPECIFICHE 1.22 e README aggiornati. La validazione dell'import era già nello step 2 |

---

## 4. Decisioni

| # | Decisione | Proposta | Stato |
|---|---|---|---|
| 1 | Unione degli asset esistenti (§ 2.3) | Per simbolo, poi per nome; dati dal più recente; posizioni doppie in un conto unite | Confermata il 6 dicembre 2026 |
| 2 | Prezzi (§ 2.4) | Storico dei prezzi, uno per giorno e strumento; il prezzo attuale è l'ultimo | Confermata il 6 dicembre 2026 |
| 3 | Prezzo dei movimenti (§ 2.4) | Diventa un prezzo dello strumento per quel giorno, salvo un prezzo manuale | Confermata il 6 dicembre 2026 |
| 4 | Nomi (§ 2.2) | `asset` resta la posizione; nuovi `instrument` e `instrument_price` | Confermata il 6 dicembre 2026 |
| 5 | Dove sta l'anagrafica (§ 2.5) | Nel tab Conti, riga "Strumenti" nell'elenco dei conti | Confermata il 6 dicembre 2026 |
| 6 | Trasferimento (§ 2.6) | Destinazione sempre lo stesso strumento, posizione creata se manca | Confermata il 6 dicembre 2026 |
| 7 | Controllo dei trasferimenti (§ 2.2) | Nel repository, come gli altri controlli | Confermata il 6 dicembre 2026 |
| 8 | Identità di uno strumento (§ 2.2, § 2.6) | Nome e simbolo entrambi obbligatori; la coppia è unica, senza distinguere maiuscole e minuscole. Sostituisce il simbolo facoltativo e unico da solo. Indice nuovo con la migrazione `v6`; gli strumenti di prima senza simbolo restano finché non si modificano | Confermata il 6 dicembre 2026 |

La decisione 6 sostituisce, per i trasferimenti, la scelta dell'asset di destinazione di [PIANO-ASSET.md § 5](PIANO-ASSET.md#5-estensione-trasferimento-di-asset-tra-conti). Le decisioni 2 e 3 sostituiscono la decisione 11 di PIANO-ASSET: il prezzo di un movimento non sovrascrive più il prezzo attuale, ma si aggiunge allo storico.
