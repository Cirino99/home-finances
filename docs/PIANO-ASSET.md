# Piano di sviluppo — Asset nei conti

> Funzionalità nuova. Le specifiche di riferimento sono in [SPECIFICHE.md](SPECIFICHE.md): i rimandi `§` puntano lì.
> Versione 1.1 — 5 dicembre 2026: aggiunto il trasferimento di asset tra conti (§ 5), con tutte le decisioni confermate.
> Stato — 5 dicembre 2026: sviluppo completato, step 0–7 con 6a–6c (§ 3.3). Restano le prove manuali (§ 3.2, § 5.5.1).
> Versione 1.0 — 5 dicembre 2026: tutte le decisioni del § 4 sono confermate.
> Nota — 7 dicembre 2026: le migrazioni `v3` e `v4` di questo piano sono confluite nell'unica migrazione iniziale ([PIANO-CONSOLIDAMENTO-DB.md](PIANO-CONSOLIDAMENTO-DB.md)); la tabella `asset` è oggi la posizione di uno strumento ([PIANO-ANAGRAFICA-ASSET.md](PIANO-ANAGRAFICA-ASSET.md)).

---

## 1. Obiettivo

Tenere traccia degli investimenti dentro i conti: azioni, ETF, criptovalute, materie prime e simili. In sintesi:

- **Asset in un conto:** ogni conto può contenere asset, con quantità posseduta, **prezzo medio di carico** e **prezzo attuale**, inserito a mano. L'app mostra il valore e se l'asset è in profitto o in perdita.
- **Acquisto e vendita:** dal dettaglio di un conto. Un acquisto è un'**uscita di liquidità** dal conto, una vendita un'**entrata**. Si compra solo entro la liquidità disponibile, e si vende solo entro la quantità posseduta.
- **Asset pregressi:** si possono registrare asset già posseduti, con quantità e prezzo medio di carico, senza toccare la liquidità del conto.
- **Saldi:** la liquidità resta separata dal valore degli asset. Il tab Conti mostra anche gli investimenti e il patrimonio.

---

## 2. Decisioni di progetto

### 2.1 Concetti

| Termine | Significato |
|---|---|
| **Asset** | Uno strumento posseduto in un conto: nome, simbolo facoltativo (es. `VWCE`, `BTC`), tipo, prezzo attuale. Appartiene a **un solo conto**: lo stesso ETF su due conti sono due asset distinti, ognuno con il suo prezzo medio |
| **Movimento di asset** | Acquisto, vendita o carico pregresso, con quantità e controvalore |
| **Liquidità** | Il saldo del conto come oggi (§ 6.4), più vendite e meno acquisti |
| **Prezzo medio di carico (PMC)** | Costo di carico ÷ quantità posseduta |
| **Valore** | Quantità × prezzo attuale |
| **Profitto o perdita non realizzati** | Valore − costo di carico, in valore e in percentuale |
| **Profitto o perdita realizzati** | Alla vendita: incasso − PMC × quantità venduta |
| **Patrimonio** | Liquidità + valore degli asset |

Tipi di asset: Azioni, ETF, Obbligazioni, Criptovalute, Materie prime, Altro. Servono per l'icona e per raggruppare; non cambiano i calcoli.

### 2.2 Modello dati

Due tabelle nuove, con la migrazione `v3`:

```sql
-- Migrazione v3. v1 e v2 non si toccano (§ 6.2).
CREATE TABLE asset (
    id                  TEXT PRIMARY KEY NOT NULL,
    account_id          TEXT NOT NULL REFERENCES account(id) ON DELETE RESTRICT,
    name                TEXT NOT NULL,
    symbol              TEXT,                         -- ticker, facoltativo
    kind                TEXT NOT NULL CHECK (kind IN ('stock','etf','bond','crypto','commodity','other')),
    currency            TEXT NOT NULL,                -- quella del conto
    current_price       INTEGER CHECK (current_price >= 0), -- per unità, scala 10^8; NULL se mai inserito
    current_price_date  TEXT,                         -- YYYY-MM-DD dell'ultimo aggiornamento
    is_archived         INTEGER NOT NULL DEFAULT 0,
    sort_order          INTEGER NOT NULL DEFAULT 0,
    created_at          TEXT NOT NULL,
    updated_at          TEXT NOT NULL
);

CREATE TABLE asset_trade (
    id          TEXT PRIMARY KEY NOT NULL,
    asset_id    TEXT NOT NULL REFERENCES asset(id) ON DELETE RESTRICT,
    kind        TEXT NOT NULL CHECK (kind IN ('buy','sell','opening')),
    quantity    INTEGER NOT NULL CHECK (quantity > 0), -- scala 10^8
    amount      INTEGER NOT NULL CHECK (amount > 0),   -- controvalore in unità minori (§ 6.1)
    date        TEXT NOT NULL,                         -- YYYY-MM-DD
    note        TEXT,
    created_at  TEXT NOT NULL,
    updated_at  TEXT NOT NULL
);

CREATE INDEX idx_asset_account     ON asset(account_id);
CREATE INDEX idx_asset_trade_asset ON asset_trade(asset_id, date, created_at);
CREATE INDEX idx_asset_trade_date  ON asset_trade(date DESC, created_at DESC);
```

- **Quantità con 8 decimali** (scala 10^8), per le frazioni di criptovalute ed ETF. Il massimo, circa 92 miliardi di unità, basta.
- **Prezzo attuale con 8 decimali** (scala 10^8), per gli asset che valgono frazioni di centesimo. Il controvalore dei movimenti resta in centesimi, come ogni importo (§ 6.1): è il denaro che entra o esce davvero dal conto.
- **Il prezzo unitario di un movimento non si salva:** è controvalore ÷ quantità. Così non esistono due valori che possono non tornare.
- Niente `Double`, come nel resto dell'app: i calcoli usano `Decimal`.
- **`opening`** è il carico pregresso: conta per quantità e prezzo medio, non per la liquidità.
- Ogni scrittura aggiorna `last_modified_at` e `last_modified_by` nella stessa transazione (§ 6.2).
- La valuta dell'asset è quella del conto; in v1 ce n'è una sola.

**Perché una tabella propria e non operazioni con una categoria "Investimenti":** quantità e asset non hanno posto in `operation`, e un'operazione collegata andrebbe tenuta allineata a ogni modifica (lo stesso motivo per cui i trasferimenti hanno una tabella propria). Il conteggio nelle entrate e nelle uscite si ottiene aggiungendo `asset_trade` alle query degli aggregati (§ 2.4).

### 2.3 Calcoli

**Posizione di un asset:** si ripercorrono i movimenti in ordine di data e di creazione, con il **metodo del costo medio**:

| Movimento | Quantità | Costo di carico | Realizzato |
|---|---|---|---|
| Acquisto o carico pregresso | + quantità | + controvalore | — |
| Vendita | − quantità | − PMC × quantità venduta | + controvalore − PMC × quantità venduta |

- Una vendita non cambia il prezzo medio di chi resta.
- Quando la quantità torna a zero, il costo di carico si azzera: un nuovo acquisto riparte da capo.
- Gli arrotondamenti si fanno solo alla fine, sui valori mostrati, in centesimi.

**Liquidità di un conto** = `initial_balance` + entrate − uscite + trasferimenti ricevuti − trasferimenti inviati − acquisti + vendite. I carichi pregressi non contano.

**Valore degli asset di un conto** = somma di quantità × prezzo attuale. Un asset senza prezzo attuale vale il suo costo di carico, con l'indicazione "prezzo da inserire", e resta fuori dal profitto o perdita.

**Patrimonio** = liquidità + valore degli asset. **Patrimonio totale** = somma su tutti i conti, archiviati compresi (come il saldo totale, § 6.4).

### 2.4 Statistiche: acquisti e vendite contano (decisione 2)

- **Entrate e uscite del mese** (Home, Storico › Mesi e Anni, grafici): un acquisto è un'uscita, una vendita un'entrata, per l'intero controvalore. I carichi pregressi no.
- **Conseguenza da sapere:** nei mesi con investimenti le uscite crescono, e vendere un ETF da 10.000 € è un'entrata di 10.000 €, non solo del guadagno. Il filtro "Investimenti" dello Storico permette di vederli a parte.
- Nelle righe degli aggregati non c'è una categoria: dove le categorie contano (filtro per categoria nello Storico), acquisti e vendite restano fuori.

### 2.5 Regole di validazione

- **Acquisto:** quantità > 0, controvalore > 0 e **non oltre la liquidità del conto**. Oltre, non si salva: "Liquidità disponibile: 1.250,00 €". Diverso dai trasferimenti, dove è solo un avviso, perché qui lo chiede la funzionalità.
- **Vendita:** quantità > 0 e **non oltre la quantità posseduta** alla data della vendita.
- **Modifica ed eliminazione** di un movimento passato: si ricontrolla tutta la storia dell'asset. Se una vendita successiva superasse la quantità posseduta, non si salva. Lo stesso vale per una modifica che porterebbe la liquidità sotto il costo di un acquisto.
- **Carico pregresso:** quantità > 0, costo totale > 0 (o PMC > 0), data facoltativa: di default oggi.
- **Prezzo attuale:** ≥ 0, al massimo 8 decimali.
- Nota: facoltativa, massimo 200 caratteri, come gli altri movimenti.

### 2.6 Dove si vede

```
Conti
├── Card: Patrimonio totale            ← nuovo: liquidità e investimenti sotto
├── Conti attivi: nome, liquidità, e "Asset 3.400 €" se ne ha
└── Dettaglio conto
     ├── Liquidità (grande), Asset, Patrimonio
     ├── Sezione "Asset"                ← nuova
     │    riga: icona del tipo, nome e simbolo, quantità, valore,
     │          profitto/perdita in valore e % (verde/rosso con il segno)
     │    "Mostra chiusi" per gli asset a quantità zero
     ├── Ultime 5 movimentazioni (con acquisti e vendite)
     └── Toolbar: Trasferisci · menu "+": Compra asset · Aggiungi asset posseduto

Dettaglio asset
├── Valore, profitto/perdita non realizzati (valore e %), realizzati
├── Quantità, prezzo medio di carico, prezzo attuale con la data
├── "Aggiorna prezzo"
├── Movimenti dell'asset → dettaglio del movimento
└── Toolbar: Compra · Vendi · menu: Modifica, Archivia/Elimina
```

### 2.7 Editor

**Compra / Vendi** (sheet, come gli altri editor, § 8.5):

| Campo | Controllo | Default | Validazione |
|---|---|---|---|
| Asset | `Picker` degli asset del conto, più "Nuovo asset…" (solo in acquisto) | L'asset da cui si è partiti | Obbligatorio |
| Quantità | Campo numerico, fino a 8 decimali | Vuoto | > 0; in vendita non oltre il posseduto |
| Prezzo unitario | Campo numerico, fino a 8 decimali | Il prezzo attuale, se c'è | > 0 |
| Totale | Calcolato: quantità × prezzo, arrotondato al centesimo; si può correggere con l'importo esatto del broker | — | > 0; in acquisto non oltre la liquidità |
| Data | `DatePicker` (solo data) | Oggi | Nessun limite |
| Nota | `TextField` multilinea | Vuota | Facoltativa, 200 caratteri |

- Sotto il totale: liquidità disponibile del conto (acquisto) o quantità posseduta (vendita).
- Dopo un acquisto o una vendita il **prezzo attuale** diventa quello del movimento, se è più recente dell'ultimo aggiornamento: è il prezzo più fresco che l'app conosce.

**Nuovo asset:** nome, simbolo facoltativo, tipo.

**Aggiungi asset posseduto** (carico pregresso): nuovo asset o asset esistente del conto, quantità, prezzo medio di carico (oppure costo totale), data facoltativa. Testo: "Non cambia la liquidità del conto."

**Aggiorna prezzo:** campo del prezzo per unità e data, default oggi.

### 2.8 Storico, Home e CSV

- **Storico › Operazioni:** acquisti e vendite sono movimenti, con una riga propria: simbolo `chart.line.uptrend.xyaxis` sul nuovo colore `investment` del DesignSystem, titolo "Acquisto VWCE" / "Vendita BTC", sotto quantità e conto. Segno "−" per l'acquisto e "+" per la vendita, come le uscite e le entrate.
- Nuovo filtro per tipo **"Investimenti"**; il filtro per conto li comprende; la ricerca guarda nome e simbolo dell'asset.
- I carichi pregressi **non sono movimenti di liquidità**: compaiono solo tra i movimenti dell'asset.
- **Home:** acquisti e vendite nei totali del mese (§ 2.4) e tra le ultime operazioni.
- **CSV:** una riga per acquisto e vendita, con `tipo` = "Acquisto" / "Vendita", `categoria` vuota, la quantità nella nota. I carichi pregressi no.

### 2.9 Archiviazione e cancellazione

- **Asset:** senza movimenti si cancella; con movimenti si archivia. Un asset archiviato non si può comprare. Con quantità diversa da zero, archiviarlo chiede conferma: il suo valore resta nel patrimonio.
- **Movimento di asset:** si elimina dal suo dettaglio, con conferma e con i controlli del § 2.5.
- **Conto:** un conto con asset si archivia invece di cancellarsi, come con operazioni e trasferimenti. Con asset a quantità diversa da zero, l'avviso di rimozione (§ 8.7) cita anche il loro valore.

### 2.10 Export e import

- Il file `.homefinances` contiene le tabelle nuove. Un file `v1` o `v2` resta importabile e viene migrato; un file `v3` su un'app che ha solo la `v2` viene rifiutato come "versione più recente" (§ 10.4).
- La validazione controlla anche le righe nuove: tipi, quantità e importi positivi, asset e conto esistenti, e che nessuna vendita superi la quantità posseduta.
- Schermata di confronto dell'import: "Movimenti" comprende acquisti e vendite.
- La cifratura (§ 5.7) non cambia: le tabelle nuove stanno nello stesso database.

### 2.11 Fuori scope

- Prezzi scaricati dalla rete: violerebbero il principio "nessun dato in rete" (§ 2). Possibile evoluzione facoltativa (§ 13).
- Commissioni, tasse e bolli: chi le paga le include nel totale dell'acquisto o le registra come uscita (decisione 3).
- Dividendi e cedole: si registrano come entrate normali.
- Asset in una valuta diversa da quella del conto, frazionamenti, vendite allo scoperto, metodi FIFO o per lotti.
- Storico dei prezzi e grafici dell'andamento del portafoglio: si salva solo l'ultimo prezzo.

---

## 3. Piano di sviluppo

Ogni step si chiude con il codice che compila e i test che passano. Compilazione e test li esegui tu. Dopo la tua conferma ti propongo il commit, poi si passa allo step successivo.

| Step | Contenuto | File principali | Uscita |
|---|---|---|---|
| **0** | Decisioni confermate. Specifiche alla 1.19: § 6 (schema e calcoli), § 8 (Conti, nuove schermate), § 10 (export, CSV), § 11 (test), § 13 | `docs/` | Specifiche allineate |
| **1** | **Core.** `Asset`, `AssetID`, `AssetKind`, `AssetTrade` e `AssetTradeKind`, tipi per quantità e prezzo a 8 decimali con il loro campo di testo. `AssetPosition`: calcolo con il costo medio, realizzato e non realizzato. Draft con le regole del § 2.5. Saldi con liquidità, asset e patrimonio. Protocollo `AssetRepository` | nuovo `Core/Assets.swift`, `Core/Transfers.swift`, `Core/Repositories.swift`, `Core/Money.swift` + test in `CoreTests` | Il modello di dominio compila, test dei calcoli |
| **2** | **Persistence.** Migrazione `v3`. `GRDBAssetRepository`: asset, movimenti, prezzo, controlli su liquidità e quantità nella stessa transazione. Liquidità e valore negli `observeBalances`. Acquisti e vendite negli aggregati del mese. Archiviazione di conti e asset. Inspector e riepilogo dell'import | `Persistence/AppDatabase.swift`, nuovo `Persistence/AssetRepository.swift`, `OperationRepository.swift`, `MovementRepository.swift`, `CatalogRepositories.swift`, `DatabaseInspector.swift`, `RowMapping.swift` + test | Strato dati completo, compresi migrazione da `v2` e import di file vecchi |
| **3** | **Editor.** Compra/Vendi, nuovo asset, asset posseduto, aggiorna prezzo, modifica dell'asset. Dettaglio del movimento con Modifica ed Elimina. Richieste nel router, sheet dalla radice. Colore `investment` | `Features/OperationEditor/` (nuovi `AssetTrade*`, `AssetEditor*`), `RootTabView.swift`, `DesignSystem/Colors.swift` + test | Si comprano, vendono e caricano asset |
| **4** | **Conti.** Patrimonio totale, asset nelle righe dei conti, sezione Asset nel dettaglio del conto, dettaglio asset, menu "+" | `Features/Accounts/` + test in `AccountsFeatureTests` | Asset visibili con valore e profitto/perdita |
| **5** | **Storico e Home.** `MovementListItem`, `MovementID` e `MovementKind` con acquisti e vendite, e l'elenco dei movimenti con `UNION ALL`. Righe di acquisti e vendite, filtro "Investimenti", ricerca, CSV | `Features/History/`, `Features/Home/`, `DesignSystem/` + test | Movimenti di liquidità completi ovunque |
| **6** | **Archiviazione ed export.** Archiviazione degli asset, avvisi alla rimozione di un conto con asset, prove di export e import con asset | `Features/Settings/CatalogViews.swift`, `Features/Accounts/` + test | Nessun caso lasciato a metà |
| **7** | **Rifinitura.** VoiceOver ("Azioni, VWCE, 12 quote, 1.320 euro, in profitto del 6,4 %"), Dynamic Type, testi nel catalogo, prove manuali su iPhone, iPad e Mac, README | nuove viste, `Localizable.xcstrings`, `README.md` | Funzionalità pronta |

### 3.1 Dipendenze tra gli step

- Lo step 1 viene prima di tutto, e lo step 2 prima delle feature.
- Lo step 3 viene prima del 4, che apre i suoi editor. Il 5 può andare dopo il 2, ma tocca le righe del DesignSystem usate anche dal 4: conviene farli in ordine.
- Come per i trasferimenti, ogni step aggiunge al router solo le route che usa.
- Per lo stesso motivo il nuovo caso di `MovementListItem` arriva con lo step 5, insieme a tutti gli `switch` di Storico, Home, Conti e DesignSystem che lo devono gestire: aggiunto prima, lascerebbe il progetto senza compilare.

### 3.2 Test previsti

**Unit test:**
- Costo medio: acquisti a prezzi diversi, vendita parziale che non cambia il PMC, vendita totale che azzera il costo, nuovo acquisto dopo la chiusura, carico pregresso seguito da acquisti.
- Realizzato e non realizzato, in valore e in percentuale; asset senza prezzo attuale.
- Quantità e prezzi a 8 decimali: lettura, scrittura, arrotondamento del totale al centesimo.
- Draft: acquisto oltre la liquidità, vendita oltre il posseduto, valori a zero, nota troppo lunga.

**Test di integrazione:**
- Migrazione di un database `v2` con dati: tutto resta, le tabelle nuove sono vuote.
- Liquidità: acquisti e vendite contano, i carichi pregressi no; patrimonio e patrimonio totale con conti archiviati.
- Aggregati del mese, dei mesi e degli anni con acquisti (uscite) e vendite (entrate).
- Modifica ed eliminazione di un movimento passato rifiutate se rendono incoerente la storia.
- Elenco dei movimenti: ordine stabile con operazioni, trasferimenti e investimenti; filtro "Investimenti"; filtro per conto; ricerca per simbolo.
- Archiviazione: conto con soli asset archiviato e non cancellato; asset con movimenti archiviato.
- Export → import con asset: dati identici; file con una vendita oltre il posseduto rifiutato; import di un file `v2`.

**Prove manuali:**
- Asset pregresso su un conto → liquidità invariata → aggiorna prezzo → profitto/perdita.
- Acquisto oltre la liquidità rifiutato; acquisto valido → liquidità ridotta, uscita nel mese, riga nello Storico.
- Vendita parziale → PMC invariato, realizzato corretto, entrata nel mese.
- iPhone, iPad e Mac per le nuove schermate; VoiceOver e Dynamic Type.

### 3.3 Stato

| Step | Commit | Note |
|---|---|---|
| 0 | `652991e` | |
| 1 | `920f294` | Il nuovo caso di `MovementListItem` e il CSV passano allo step 5 (§ 3.1) |
| 2 | `040a568` | Il valore degli asset nei saldi si calcola in Swift, non in SQL: serve il costo medio. Il test della corruzione del file ora danneggia tutto dopo l'intestazione |
| 3 | `53943fd` | Gli editor si aprono dall'interfaccia dallo step 4. In modifica tipo e asset del movimento restano fissi |
| 4 | `0a134f8` | Archivia, Ripristina ed Elimina dell'asset sono già qui, nel dettaglio dell'asset |
| 5 | `9cb0512` | "Entrate" e "Uscite" dello Storico restano le sole operazioni: acquisti e vendite stanno sotto "Investimenti", pur contando nei totali del mese |
| 6 | `4fa4a12` | Avviso alla rimozione di un conto con asset: ne cita il valore e dice che il conto verrà archiviato. Validazione dell'import e test di export e import erano già nello step 2 |
| 6a | `71c0885` | Posizioni, saldi e controlli ripercorrono tutti gli asset insieme (`AssetPortfolio`) |
| 6b | `af7b86a` | Nel dettaglio dell'asset movimenti e trasferimenti stanno nello stesso elenco |
| 6c | `2a80512` | Nell'elenco dei movimenti il trasferimento usa le colonne dell'asset già presenti per l'origine e nuove colonne per la destinazione |
| 7 | — | Righe dei movimenti dell'asset impilate con le dimensioni di accessibilità; a voce il trasferimento dice la direzione invece del segno. README e prove manuali con asset e trasferimenti. Testi delle feature nel catalogo: come per i conti, Xcode non estrae quelli dei pacchetti (§ 9 delle specifiche) |

---

## 4. Decisioni

| # | Decisione | Scelta | Stato |
|---|---|---|---|
| 1 | Prezzo attuale (§ 2.7) | Inserito a mano, con la data dell'ultimo aggiornamento | Confermata il 5 dicembre 2026 |
| 2 | Acquisti e vendite nelle statistiche (§ 2.4) | Contano come uscite ed entrate del mese, per l'intero controvalore | Confermata il 5 dicembre 2026 |
| 3 | Commissioni (§ 2.11) | Nessun campo: si includono nel totale | Confermata il 5 dicembre 2026 |
| 4 | Saldi (§ 2.3, § 2.6) | Liquidità separata dal valore degli asset; patrimonio come somma | Confermata il 5 dicembre 2026 |
| 5 | Modello dati (§ 2.2) | Tabelle `asset` e `asset_trade`, migrazione `v3` | Confermata il 5 dicembre 2026 |
| 6 | Un asset appartiene a un solo conto (§ 2.1) | Sì: lo stesso strumento su due conti sono due asset | Confermata il 5 dicembre 2026 |
| 7 | Metodo di calcolo (§ 2.3) | Costo medio, con profitto/perdita realizzati alla vendita | Confermata il 5 dicembre 2026 |
| 8 | Acquisto oltre la liquidità (§ 2.5) | Bloccato, non solo un avviso | Confermata il 5 dicembre 2026 |
| 9 | Precisione (§ 2.2) | Quantità e prezzo attuale con 8 decimali; importi in centesimi | Confermata il 5 dicembre 2026 |
| 10 | Inserimento nell'editor (§ 2.7) | Quantità e prezzo unitario; totale calcolato e correggibile | Confermata il 5 dicembre 2026 |
| 11 | Prezzo attuale dopo un movimento (§ 2.7) | Aggiornato al prezzo del movimento, se più recente | Confermata il 5 dicembre 2026 |
| 12 | Carichi pregressi (§ 2.8) | Solo tra i movimenti dell'asset, fuori da Storico, statistiche e CSV | Confermata il 5 dicembre 2026 |
| 13 | Asset senza prezzo attuale (§ 2.3) | Valgono il costo di carico, con "prezzo da inserire" | Confermata il 5 dicembre 2026 |
| 14 | Dove si compra (§ 2.6) | Menu "+" nel dettaglio del conto e pulsanti nel dettaglio dell'asset | Confermata il 5 dicembre 2026; sostituita dalle decisioni 4 e 5 di [PIANO-GRAFICA.md](PIANO-GRAFICA.md#4-decisioni) |

---

## 5. Estensione: trasferimento di asset tra conti

Come per la liquidità (trasferimenti, § 8.8 delle specifiche), si possono spostare quote di un asset da un conto a un altro: per esempio da un exchange a un wallet, o da un broker a un altro.

### 5.1 Regole

- **Si sposta una quantità**, anche solo una parte di quella posseduta; di default tutta (decisione 15).
- **Il prezzo medio di carico si conserva:** chi riceve prende la quota del costo di carico di ciò che arriva. Nessun profitto o perdita realizzati, nessun cambiamento della liquidità, nessun effetto sulle entrate e uscite del mese.
- **Origine e destinazione sono asset di conti diversi**, con la stessa valuta. Nello stesso conto un trasferimento non avrebbe senso.
- **Asset di destinazione:** uno del conto di destinazione, oppure uno nuovo creato nella stessa transazione, con nome, simbolo, tipo e prezzo attuale dell'origine. L'editor propone l'asset del conto con lo stesso simbolo, o lo stesso nome, se c'è.
- **Quantità:** non oltre quella posseduta dall'origine alla data del trasferimento. Come per le vendite, si ricontrolla tutta la storia anche dopo una modifica o un'eliminazione: se la destinazione ha venduto quote arrivate con il trasferimento, toglierlo non è possibile.

### 5.2 Modello dati

Tabella nuova con la migrazione `v4` (decisione 17): la `v3` resta com'è.

```sql
CREATE TABLE asset_transfer (
    id             TEXT PRIMARY KEY NOT NULL,
    from_asset_id  TEXT NOT NULL REFERENCES asset(id) ON DELETE RESTRICT,
    to_asset_id    TEXT NOT NULL REFERENCES asset(id) ON DELETE RESTRICT,
    quantity       INTEGER NOT NULL CHECK (quantity > 0), -- scala 10^8
    date           TEXT NOT NULL,                         -- YYYY-MM-DD
    note           TEXT,
    created_at     TEXT NOT NULL,
    updated_at     TEXT NOT NULL,
    CHECK (from_asset_id <> to_asset_id)
);

CREATE INDEX idx_asset_transfer_from ON asset_transfer(from_asset_id);
CREATE INDEX idx_asset_transfer_to   ON asset_transfer(to_asset_id);
CREATE INDEX idx_asset_transfer_date ON asset_transfer(date DESC, created_at DESC);
```

- **Il costo trasferito non si salva** (decisione 19): si ricava ripercorrendo i movimenti. Così una modifica a un acquisto precedente si riflette da sola sul prezzo medio della destinazione. Il ripercorso diventa unico per tutti gli asset collegati da trasferimenti, in ordine di data, creazione e id.
- **Calcolo:** in uscita, quantità − q e costo − costo × q ÷ quantità, senza realizzato; in entrata, quantità + q e costo + quel costo.
- Un asset con trasferimenti ha movimenti: si archivia invece di cancellarsi.

### 5.3 Dove si vede

- **Dettaglio dell'asset:** tra i movimenti, "Trasferito a Wallet" e "Ricevuto da Broker", con la quantità.
- **Dettaglio dell'asset, toolbar:** nuovo pulsante "Trasferisci" accanto a Compra e Vendi, se l'asset è posseduto e ci sono altri conti attivi.
- **Storico** (decisione 16): movimento sotto il filtro "Investimenti", titolo "Trasferimento VWCE", sotto "Broker → Wallet" e la quantità. Al posto dell'importo la quantità, senza segno, nel colore degli investimenti (decisione 22): non è denaro che entra o esce. Il filtro per conto lo mostra per entrambi i conti. Nessun effetto sui totali.
- **Home:** tra le ultime operazioni, come gli altri movimenti.
- **CSV** (decisione 21): una riga con tipo "Trasferimento asset", importo vuoto, conto "Broker → Wallet", nella nota l'asset e la quantità.
- **Export e import:** la tabella è nel file `.homefinances`; un file `v3` resta importabile. La validazione controlla le righe e ripercorre tutti gli asset insieme.

### 5.4 Editor

| Campo | Controllo | Default | Validazione |
|---|---|---|---|
| Asset | Fisso: quello da cui si è partiti | — | Posseduto |
| Quantità | Campo numerico, fino a 8 decimali | Tutta la quantità posseduta | > 0, non oltre il posseduto alla data |
| A | `Picker` dei conti attivi, escluso quello dell'asset | Il primo | Obbligatorio |
| Asset di destinazione | `Picker` degli asset del conto, più "Nuovo asset (copia)" | Lo stesso simbolo o nome, altrimenti nuovo | Obbligatorio |
| Data | `DatePicker` | Oggi | Nessun limite |
| Nota | `TextField` multilinea | Vuota | Facoltativa, 200 caratteri |

Sotto la quantità: posseduti e prezzo medio che arriva a destinazione. In modifica, asset di origine e di destinazione restano fissi (decisione 20).

### 5.5 Step

Si inseriscono prima dello step 7 (rifinitura), che a quel punto copre anche i trasferimenti di asset.

| Step | Contenuto | File principali | Uscita |
|---|---|---|---|
| **6a** | **Core e Persistence.** `AssetTransfer` e il suo draft; ripercorso unico degli asset in `Core` (`AssetPortfolio`), usato da posizioni, saldi e controlli. Migrazione `v4`, scritture nel repository degli asset con i controlli, asset di destinazione nuovo nella stessa transazione, letture per il dettaglio, inspector. Specifiche alla 1.20 | `Core/Assets.swift`, `Persistence/AppDatabase.swift`, `Persistence/AssetRepository.swift`, `DatabaseInspector.swift` + test | Trasferimenti salvati, prezzo medio conservato |
| **6b** | **Editor e dettaglio.** Editor del trasferimento, dettaglio con Modifica ed Elimina, "Trasferisci" nel dettaglio dell'asset, righe nei movimenti dell'asset | `Features/OperationEditor/`, `Features/Accounts/AssetDetail.swift`, router + test | Si trasferisce dall'app |
| **6c** | **Storico, Home e CSV.** Nuovo caso di `MovementListItem`, `UNION ALL`, righe, filtro e ricerca, CSV | `Core`, `Persistence/MovementRepository.swift`, `DesignSystem/MovementRow.swift`, Storico, Home + test | Trasferimenti visibili ovunque |

### 5.5.1 Prove manuali

- Trasferimento di una parte delle quote verso un conto senza quell'asset: "Nuovo asset (copia)", stesso prezzo medio nei due conti, liquidità invariata.
- Trasferimento verso un conto che ha già lo stesso asset: proposto per simbolo, prezzo medio mescolato.
- Correzione dell'acquisto originale: il prezzo medio della destinazione segue.
- Vendita di quote ricevute, poi tentativo di eliminare il trasferimento: rifiutato con la spiegazione.
- Storico: il trasferimento compare con il filtro "Investimenti" e con il filtro su ciascuno dei due conti, senza importo; i totali del mese non cambiano.
- Senza un altro conto con la stessa valuta: l'editor lo spiega.

### 5.6 Decisioni

| # | Decisione | Scelta | Stato |
|---|---|---|---|
| 15 | Quantità trasferibile (§ 5.1) | Anche solo una parte; di default tutta | Confermata il 5 dicembre 2026 |
| 16 | Trasferimenti nello Storico (§ 5.3) | Sì, sotto "Investimenti", senza effetto sui totali | Confermata il 5 dicembre 2026 |
| 17 | Migrazione (§ 5.2) | Nuova `v4`; la `v3` non cambia | Confermata il 5 dicembre 2026 |
| 18 | Asset di destinazione (§ 5.1) | Uno del conto, proposto per simbolo o nome, oppure uno nuovo copiato dall'origine | Confermata il 5 dicembre 2026 |
| 19 | Costo trasferito (§ 5.2) | Calcolato ripercorrendo i movimenti, non salvato | Confermata il 5 dicembre 2026 |
| 20 | Modifica di un trasferimento (§ 5.4) | Quantità, data e nota; asset di origine e destinazione fissi | Confermata il 5 dicembre 2026 |
| 21 | CSV (§ 5.3) | Una riga, importo vuoto, conto "A → B" | Confermata il 5 dicembre 2026 |
| 22 | Riga nello Storico (§ 5.3) | Quantità al posto dell'importo, senza segno | Confermata il 5 dicembre 2026 |
| 23 | Conti dello stesso trasferimento (§ 5.1) | Sempre diversi, con la stessa valuta | Confermata il 5 dicembre 2026 |
