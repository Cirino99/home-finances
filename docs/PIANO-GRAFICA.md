# Piano di sviluppo — Coerenza grafica su iPhone, iPad e Mac

> Rifinitura dell'interfaccia esistente. L'analisi di partenza è in [ANALISI-GRAFICA.md](ANALISI-GRAFICA.md), da cui vengono i codici tra parentesi (N1, T2…). I rimandi `§` puntano a [SPECIFICHE.md](SPECIFICHE.md).
> Stato — 6 dicembre 2026: sviluppo completato, step 1–8 (§ 3.2). Restano le prove manuali del § 3.1 sull'insieme.
> Versione 1.0 — 5 dicembre 2026: tutte le decisioni del § 4 sono confermate.

---

## 1. Obiettivo

- Ogni schermata deve avere lo stesso aspetto e lo stesso comportamento su iPhone, iPad e Mac, entro i limiti delle HIG di ogni piattaforma.
- Le parti ripetute (icone, testate, misure) diventano componenti del DesignSystem, così non possono più divergere.

**Fuori scope:**
- funzionalità nuove;
- modifiche ai dati o al database;
- traduzioni;
- l'icona dell'app.

---

## 2. Decisioni di progetto

### 2.1 Elenchi e navigazione (N1, N2, N3)

- **Stile degli elenchi su Mac:** lo stesso in tutta l'app (decisione 1). Su iPhone e iPad non cambia nulla.
- **Barra del dettaglio su Mac** (decisione 2):
  - resta la colonna affiancata di oggi;
  - il titolo e "Indietro" passano nella toolbar della finestra, al posto della fascia disegnata a mano, se SwiftUI lo permette senza far tornare il vuoto a sinistra del § 7.3;
  - se non è possibile, la fascia resta, allineata nelle misure alla toolbar.
- **Titoli dei dettagli:** al posto di "Dettaglio", il tipo di movimento (decisione 3):

| Dettaglio | Titolo |
|---|---|
| Operazione | "Entrata" o "Uscita" |
| Trasferimento di denaro | "Trasferimento" |
| Movimento di asset | "Acquisto", "Vendita" o "Asset già posseduto" |
| Trasferimento di asset | "Trasferimento di asset" |
| Conto e asset | invariati: il loro nome |

### 2.2 Toolbar (T1, T2, T3, T5)

- **Creazione** (decisione 4): un solo menu "+" in Home, Storico e Conti, con:
  - "Nuova operazione" (⌘N) e "Nuovo trasferimento" (⇧⌘N);
  - nel dettaglio di un conto attivo, anche "Compra asset" e "Aggiungi asset posseduto", che partono da quel conto.

  Il "Trasferisci" separato della toolbar di Conti entra nel menu; "Gestisci conti" resta dov'è.
- **Dettaglio asset** (decisione 5):
  - "Compra", "Vendi" e "Trasferisci" diventano una riga di pulsanti sotto la testata, mostrati solo quando l'azione è possibile;
  - in toolbar resta solo il menu "Altro".
- **Simbolo "Altro":** `ellipsis` invece di `ellipsis.circle`.
- **"Modifica":**
  - nei dettagli dei movimenti resta testo nella toolbar;
  - nei dettagli di conto e asset sta nel menu "Altro".

### 2.3 Componenti condivisi (D1, R1, R2, R3)

- **`CircleIcon(symbol:color:)`** nel DesignSystem: icona bianca su cerchio colorato, 34 pt scalati con il Dynamic Type. `CategoryIcon`, `TransferIcon`, `AssetIcon` e `AssetTradeIcon` diventano suoi casi, con la stessa API di oggi.
- **`DetailHeader`** per le testate dei dettagli:
  - importo o quantità grande, nel colore del tipo;
  - sotto, icona e titolo;
  - una sola etichetta VoiceOver.

  Lo usano tutti e cinque i dettagli dei movimenti. Il dettaglio asset ha lo stesso ordine (decisione 6):
  - il valore come numero grande;
  - sotto, icona e nome;
  - poi profitto o perdita;
  - infine la riga di pulsanti Compra, Vendi e Trasferisci.
- **`MovementRowLayout`:** il layout comune delle 4 righe dei movimenti, cioè icona, titolo e sottotitolo, importo e data, con il passaggio in colonna alle dimensioni di accessibilità.
- **Simboli distinti** (decisione 7):

| Movimento | Simbolo | Colore |
|---|---|---|
| Acquisto | `arrow.down.to.line` | `investment` |
| Vendita | `arrow.up.to.line` | `investment` |
| Trasferimento di asset | `arrow.left.arrow.right.square` | `investment` |
| Trasferimento di denaro | `arrow.left.arrow.right` (invariato) | `transfer` |

### 2.4 Riepiloghi e testi (D2, L1, E4)

- **Saldi** (decisione 8): nell'elenco e nel dettaglio dei conti, lo stesso schema:
  - "Patrimonio" grande (nell'elenco "Patrimonio totale");
  - sotto, "Liquidità" e "Investimenti";
  - senza asset, solo "Saldo".

  Il valore degli investimenti si mostra sempre senza segno. Nella riga del conto la voce sotto la liquidità diventa "Investimenti".
- **Elenchi dei movimenti** (decisione 9):
  - in Home e nel conto il titolo è "Ultimi movimenti", nell'asset "Movimenti";
  - lo stato vuoto è "Nessun movimento".
- **Testi uniformati:**
  - "Nuovo asset" in entrambi gli editor;
  - per l'assenza di altri conti, un solo titolo: "Serve un altro conto".

### 2.5 Azioni sulle righe (T4)

- In ogni elenco di movimenti (Home, Storico, dettaglio conto, dettaglio asset) le righe hanno le stesse azioni dello Storico (decisione 10):
  - scorrimento a sinistra: Modifica;
  - scorrimento a destra: Elimina, con conferma;
  - menu contestuale con le stesse due voci.
- La logica di modifica ed eliminazione, oggi in `OperationListView`, passa in un modificatore condiviso `.movementActions(…)`.

### 2.6 Editor e fogli (E1, E2, E3)

- **Editor di categorie e conti:**
  - conferma "Scartare le modifiche?" e `interactiveDismissDisabled`, come gli altri editor;
  - titoli "Nuova categoria" / "Modifica categoria" e "Nuovo conto" / "Modifica conto".
- **Dimensioni dei fogli su Mac:** due costanti nel DesignSystem al posto degli 11 valori di oggi:
  - modulo, 460 × 560;
  - modulo breve, 420 × 320.
- **"Totale" nell'editor dell'acquisto:** un campo della misura normale delle righe, come "Quantità" e "Prezzo".

### 2.7 Rifiniture (F1–F3, R4, R5, L2)

- **Icone grandi:** misura unica `@ScaledMetric` di 64 pt su onboarding, valuta e blocco. La copertura privacy resta fissa, perché nessuno la legge.
- **Pulsanti principali:** `.glassProminent` in onboarding e valuta.
- **Simbolo della scelta valuta:** `banknote`.
- **Grafici:**
  - altezza unica di 220 pt;
  - angoli dei tooltip e della griglia delle categorie da una costante.
- **Regole aggiunte a SPECIFICHE § 9:**
  - arancione per un avviso che non blocca il salvataggio, rosso per un errore che lo blocca;
  - il colore `transfer` non si usa mai per testi toccabili.

---

## 3. Piano di sviluppo

Ogni step compila da solo e finisce con un commit, dopo la tua conferma.

| Step | Contenuto | Rif. |
|---|---|---|
| 1 | DesignSystem: `CircleIcon`, `DetailHeader`, `MovementRowLayout`. Le schermate li adottano senza cambiare aspetto, salvo i simboli dei movimenti di asset. Le misure dei fogli e delle icone grandi arrivano con gli step 7 e 8, dove si usano | § 2.3, R1–R3 |
| 2 | Dettagli: titoli specifici, testata comune, ordine nel dettaglio asset | § 2.1, § 2.3, N3, D1 |
| 3 | Elenchi e barra del dettaglio su Mac | § 2.1, N1, N2 |
| 4 | Toolbar: "+" unico, dettaglio asset, `ellipsis` | § 2.2, T1–T3, T5 |
| 5 | Azioni sulle righe in tutti gli elenchi dei movimenti | § 2.5, T4 |
| 6 | Riepiloghi dei saldi e testi | § 2.4, D2, L1, E4 |
| 7 | Editor e fogli | § 2.6, E1–E3 |
| 8 | Rifiniture; aggiornamento di SPECIFICHE § 9, README e dello stato del piano | § 2.7 |

### 3.1 Test

- **Unitari:**
  - nessun modello cambia, salvo il modificatore delle azioni sulle righe, che riusa i metodi `delete` già testati;
  - i test dei modelli che controllano titoli o testi vanno aggiornati.
- **Prove manuali, su iPhone, iPad (verticale, orizzontale, Split View) e Mac, in chiaro e in scuro:**
  - ogni tab: stile degli elenchi, titolo, toolbar;
  - ogni dettaglio: titolo, testata, azioni;
  - righe dei movimenti in Home, Storico, conto e asset: scorrimento, menu contestuale, eliminazione con conferma;
  - dettaglio asset su iPhone in verticale: nessun elemento della toolbar in overflow;
  - editor di categorie e conti: conferma prima di scartare, chiusura con il trascinamento bloccata;
  - Dynamic Type alle dimensioni di accessibilità: righe, testate, icone di onboarding e blocco;
  - VoiceOver: testate dei dettagli lette come un solo elemento.

### 3.2 Stato

| Step | Stato |
|---|---|
| 1 | Fatto (482c3ce) |
| 2 | Fatto. Su Mac la fascia sopra il dettaglio non conosce il tipo di operazione: mostra "Operazione" e "Movimento", finché lo step 3 non sposta il titolo nella toolbar della finestra. Nuovi componenti `ActionButtonRow` e `ActionButton`, usati anche dall'aggiunta rapida in Home |
| 3 | Fatto. La barra disegnata sopra il dettaglio non c'è più: il titolo è quello del dettaglio, nella toolbar della finestra, come già per il dettaglio del conto; "Indietro" è un elemento `.navigation` della toolbar |
| 4 | Fatto. Su Mac le colonne di Storico e Conti tornano in stile sidebar (decisione 1). Menu "+" condiviso `NewItemMenu` nel DesignSystem; "Modifica" resta com'era (testo nei dettagli dei movimenti, menu "Altro" nel dettaglio asset) |
| 5 | Fatto. `MovementDeleter` in Core elimina un movimento di qualunque tipo e dà il testo dell'avviso; `movementActions` e `movementDeletionAlert` nel DesignSystem. ⌫ su Mac resta solo nello Storico, l'unico elenco con selezione |
| 6 | Fatto. Anche "Vedi tutti" e "Vedi tutti nello Storico", al maschile come i movimenti. Al posto di "Nuovo asset…" in entrambi gli editor, "Nuovo asset" senza puntini: le HIG li riservano alle azioni che chiedono altro in una finestra, e nel trasferimento non c'è altro da inserire; lì una nota sotto spiega che è una copia dell'asset di origine. Il segmento "Operazioni" dello Storico resta com'è |
| 7 | Fatto. `sheetFrame()` nel DesignSystem; le finestre (principale, Impostazioni) mantengono le loro misure. "Totale" dell'acquisto usa `DecimalField`, come quantità e prezzo |
| 8 | Fatto. `HeroSymbol` (64 pt con il Dynamic Type) su blocco, onboarding e valuta: sul blocco il lucchetto passa da `.largeTitle` a 64 pt. `DesignMetrics` per angoli e altezza dei grafici: i tooltip e la griglia delle icone del catalogo passano da 8 a 10 pt, il grafico degli anni da 200 a 220 pt. Regole di § 9 in SPECIFICHE 1.21 |

---

## 4. Decisioni

| # | Decisione | Proposta | Stato |
|---|---|---|---|
| 1 | Stile degli elenchi su Mac (§ 2.1) | `.inset` ovunque, tranne le colonne di Storico e Conti, in stile sidebar | Confermata il 5 dicembre 2026; eccezione decisa il 6 dicembre 2026: con `.inset` il Mac a volte non misurava le righe di quelle colonne e tagliava il patrimonio |
| 2 | Barra del dettaglio su Mac (§ 2.1) | Titolo e "Indietro" nella toolbar della finestra, se non torna il vuoto a sinistra; altrimenti la fascia resta, allineata nelle misure | Confermata il 5 dicembre 2026 |
| 3 | Titoli dei dettagli (§ 2.1) | Il tipo di movimento | Confermata il 5 dicembre 2026 |
| 4 | Il "+" nella toolbar (§ 2.2) | Menu "+" unico ovunque, anche nel tab Conti | Confermata il 5 dicembre 2026 |
| 5 | Azioni del dettaglio asset (§ 2.2) | Compra, Vendi e Trasferisci come pulsanti sotto la testata; in toolbar solo "Altro" | Confermata il 5 dicembre 2026 |
| 6 | Testata del dettaglio asset (§ 2.3) | Valore grande sopra, come gli altri dettagli | Confermata il 5 dicembre 2026 |
| 7 | Simboli dei movimenti di asset (§ 2.3) | Tabella del § 2.3 | Confermata il 5 dicembre 2026 |
| 8 | Riepilogo dei saldi (§ 2.4) | Patrimonio grande, sotto Liquidità e Investimenti; senza asset solo il Saldo | Confermata il 5 dicembre 2026 |
| 9 | Nome degli elenchi dei movimenti (§ 2.4) | "Ultimi movimenti" / "Movimenti"; vuoto "Nessun movimento" | Confermata il 5 dicembre 2026 |
| 10 | Azioni sulle righe (§ 2.5) | Scorrimento e menu contestuale ovunque | Confermata il 5 dicembre 2026 |

Le decisioni 4 e 5 sostituiscono la decisione 14 di [PIANO-ASSET.md](PIANO-ASSET.md#4-decisioni), cioè il menu "+" nel dettaglio del conto e i pulsanti in toolbar nel dettaglio asset.
