# Analisi della coerenza grafica — iPhone, iPad e Mac

> 5 dicembre 2026 — analisi del codice su `develop` (dopo 525eaa5), confrontato con le Human Interface Guidelines Apple e con [SPECIFICHE.md § 9](SPECIFICHE.md).
> Non ci sono screenshot: i punti vanno confermati a schermo. Nessuna modifica al codice è stata fatta.

---

## 1. Cosa è già conforme

- **Struttura:** `TabView` con `.sidebarAdaptable`:
  - tab bar su iPhone;
  - tab bar o sidebar su iPad;
  - sidebar su Mac.
  Le azioni stanno nella toolbar e non nella tab bar (§ 7.2).
- **Mac:**
  - Impostazioni in una finestra propria, aperta con ⌘,;
  - menu File con le relative scorciatoie: ⌘N, ⇧⌘N, ⇧⌘E e ⇧⌘I;
  - ⌘1, ⌘2 e ⌘3 per le sezioni;
  - ⌫ per eliminare;
  - ⌘[ per tornare indietro.
- **Moduli:** tutti con `.formStyle(.grouped)`. Annulla e Salva stanno in `.cancellationAction` e `.confirmationAction`, con le scorciatoie Esc e Invio.
- **Titoli:** le tre sezioni hanno lo stesso `.inlineLarge` su iOS. Dettagli ed editor usano `.inline`.
- **Colori:** quattro token semantici (`income`, `expense`, `transfer`, `investment`), con varianti chiare e scure, e il segno +/− sempre presente.
- **Accessibilità:**
  - le righe si impilano con le dimensioni di accessibilità;
  - etichette VoiceOver composte;
  - aree toccabili di 44 pt.
- **Stati vuoti ed errori:** `ContentUnavailableView` ovunque.
- **Conferme:** `confirmationDialog` attaccato al pulsante, perché su iOS 26 diventa un popover.

---

## 2. Problemi trovati

Priorità:
- **A** — si nota subito o va contro una regola esplicita delle HIG;
- **M** — incoerenza tra schermate;
- **B** — rifinitura.

### 2.1 Navigazione e struttura

| # | Pr. | Problema | Dove |
|---|---|---|---|
| N1 | A | **Su Mac lo stile degli elenchi cambia da un tab all'altro.** Storico e Conti usano `.sidebar` (`SelectableList`), Home e tutti i dettagli lo stile predefinito. Nel tab Conti la colonna sinistra ha quindi l'aspetto della sidebar e il dettaglio no. Le HIG riservano lo stile sidebar alla navigazione di primo livello, che su Mac è già la sidebar dei tab: così ci sono due colonne "sidebar" affiancate. | [SplitNavigation.swift:167](../Packages/DesignSystem/SplitNavigation.swift), [HomeFeature.swift:29](../Packages/Features/Home/HomeFeature.swift) |
| N2 | M | **Tre modelli di navigazione:** stack su iPhone, `NavigationSplitView` su iPad, `HStack` con barra "Indietro" disegnata a mano su Mac. La barra del Mac (`.background(.bar)`, titolo `.headline`) non è la toolbar della finestra: titolo e "Indietro" stanno in una fascia propria, sotto la toolbar dove finiscono invece le azioni del dettaglio. È stata una scelta voluta (§ 7.3, per il vuoto a sinistra della split view annidata), ma oggi è la differenza visiva più grande tra le piattaforme. | [SplitNavigation.swift:50](../Packages/DesignSystem/SplitNavigation.swift) |
| N3 | M | **Titolo "Dettaglio" generico** in 4 schermate su 5: operazione, trasferimento, movimento e trasferimento di asset. Dettaglio conto e dettaglio asset hanno invece il nome. Su Mac lo stesso "Dettaglio" compare anche nella barra di N2. Le HIG chiedono un titolo che dica dove ci si trova. | `*DetailView.swift`, [AccountsFeature.swift:30](../Packages/Features/Accounts/AccountsFeature.swift) |

### 2.2 Toolbar e azioni

| # | Pr. | Problema | Dove |
|---|---|---|---|
| T1 | A | **Dettaglio asset con fino a 4 elementi nella toolbar:** "Compra" e "Vendi" come testo, "Trasferisci" come icona, il menu "Altro". Su iPhone in verticale non ci stanno e finiscono in overflow; testo e icone mescolati. Le HIG chiedono poche azioni, e di raggruppare le altre in un menu o nella toolbar in basso. | [AssetDetail.swift:185](../Packages/Features/Accounts/AssetDetail.swift) |
| T2 | A | **Lo stesso "+" fa cose diverse.** In Home e Storico apre una nuova operazione; nel dettaglio conto apre il menu "Asset". Su iPad e Mac, nel tab Conti con un conto aperto, il "+" visibile riguarda gli asset; nel tab Conti non esiste "Nuova operazione". | [AccountsFeature.swift:256](../Packages/Features/Accounts/AccountsFeature.swift), [RootTabView.swift:162](../HomeFinances/RootTabView.swift) |
| T3 | M | **Su iOS 26 il simbolo "Altro" è `ellipsis`**, non `ellipsis.circle`: con Liquid Glass il cerchio lo disegna già il pulsante. | [AssetDetail.swift:188](../Packages/Features/Accounts/AssetDetail.swift) |
| T4 | M | **Le righe dei movimenti non hanno le stesse azioni ovunque.** Nello Storico c'è scorrimento più menu contestuale (Modifica, Elimina); in Home, nel dettaglio del conto e nel dettaglio dell'asset non c'è nessuna delle due. Le HIG chiedono che lo stesso elemento si comporti allo stesso modo. | [OperationListView.swift:209](../Packages/Features/History/OperationListView.swift), [HomeFeature.swift:155](../Packages/Features/Home/HomeFeature.swift) |
| T5 | B | **"Modifica" è testo nella toolbar dei dettagli,** mentre nel menu e nelle righe è un'icona `pencil`. È corretto per le HIG, ma va tenuto uguale ovunque: oggi lo è in tutti i dettagli tranne quello dell'asset, dove sta nel menu "Altro". | `*DetailView.swift` |

### 2.3 Schermate di dettaglio e riepiloghi

| # | Pr. | Problema | Dove |
|---|---|---|---|
| D1 | M | **La testata dei dettagli non è la stessa.** Operazione, trasferimento e movimento di asset hanno l'importo grande sopra e l'icona con il titolo sotto. L'asset ha icona e nome sopra, poi il valore. La testata dell'operazione non ha `.accessibilityElement(children: .combine)`, a differenza delle altre. Il codice è copiato in 5 file: manca un componente `DetailHeader`. | [OperationDetailView.swift:80](../Packages/Features/OperationEditor/OperationDetailView.swift), [AssetDetail.swift:225](../Packages/Features/Accounts/AssetDetail.swift) |
| D2 | M | **I riepiloghi dei saldi non sono coerenti tra elenco e dettaglio dei conti.** Nell'elenco: "Patrimonio totale" grande, poi Liquidità e **Investimenti**. Nel dettaglio: "Liquidità" grande, poi **Asset** e Patrimonio. Cambiano sia l'ordine sia la parola. In più `AmountRow` mostra il valore degli asset con il segno ("+1.000 €"), la riga del conto senza ("Asset 1.000 €"). | [AccountsFeature.swift:119](../Packages/Features/Accounts/AccountsFeature.swift), [AccountsFeature.swift:274](../Packages/Features/Accounts/AccountsFeature.swift) |
| D3 | B | **Note a piè di sezione solo in alcuni dettagli:** il trasferimento di asset spiega che la liquidità non cambia, il trasferimento di denaro no. È accettabile, ma va deciso uno schema. | [AssetTransferDetailView.swift:112](../Packages/Features/OperationEditor/AssetTransferDetailView.swift) |

### 2.4 Righe, icone e colori

| # | Pr. | Problema | Dove |
|---|---|---|---|
| R1 | M | **Due icone uguali con colore diverso.** Il trasferimento di asset usa lo stesso simbolo `arrow.left.arrow.right` del trasferimento di denaro, cambia solo il colore. L'icona è scritta a mano dentro la riga, non come componente. Le HIG chiedono di non affidarsi solo al colore: serve un simbolo diverso. | [MovementRow.swift:170](../Packages/DesignSystem/MovementRow.swift) |
| R2 | M | **Acquisto e vendita hanno la stessa icona** (`chart.line.uptrend.xyaxis`) e lo stesso colore. Il segno dell'importo li distingue, ma l'icona no, mentre per entrate e uscite c'è la categoria. | [AssetViews.swift:65](../Packages/DesignSystem/AssetViews.swift) |
| R3 | B | **Icona circolare e layout della riga copiati più volte:** l'icona in 5 punti (`CategoryIcon`, `TransferIcon`, `AssetIcon`, `AssetTradeIcon` e la versione scritta nella riga), il layout in 4 righe dei movimenti. Oggi sono identici, ma basta una modifica per farli divergere. | `DesignSystem/` |
| R4 | B | **Il colore `transfer` (indaco) è vicino al blu dell'accento di sistema:** gli importi dei trasferimenti possono sembrare link. `AccentColor` in Assets.xcassets è vuoto, quindi si usa il blu di sistema. | [Colors.swift:9](../Packages/DesignSystem/Colors.swift) |
| R5 | B | **Rosso e arancione per gli errori usati senza un criterio fisso.** Il superamento del saldo è un avviso arancione nel trasferimento di denaro, il superamento della liquidità è rosso nell'acquisto di asset. La differenza ha senso (il primo si salva, il secondo no), ma non è scritta da nessuna parte. | [TransferEditorView.swift:84](../Packages/Features/OperationEditor/TransferEditorView.swift), [AssetTradeEditorView.swift:178](../Packages/Features/OperationEditor/AssetTradeEditorView.swift) |

### 2.5 Editor e fogli

| # | Pr. | Problema | Dove |
|---|---|---|---|
| E1 | M | **Gli editor di categorie e conti si comportano diversamente dagli altri.** Non chiedono conferma prima di scartare le modifiche e non bloccano la chiusura con il trascinamento (`interactiveDismissDisabled`). Il titolo è "Categoria" o "Conto" invece di "Nuova…" o "Modifica…". | [CatalogViews.swift:559](../Packages/Features/Settings/CatalogViews.swift) |
| E2 | M | **Su Mac ogni foglio ha una dimensione minima diversa:** larghezza 420 o 460, altezza da 300 a 560, in 11 punti. Aprendo editor diversi la finestra cambia misura. Sarebbe meglio due misure standard (modulo e modulo breve) definite nel DesignSystem. | `grep "frame(minWidth"` |
| E3 | B | **Nell'editor dell'acquisto, "Totale" usa `AmountField` con `.largeTitle` dentro un `LabeledContent`.** Ne esce una riga molto più alta delle altre del modulo. Negli altri editor `AmountField` è da solo in cima, come importo principale. | [AssetTradeEditorView.swift:91](../Packages/Features/OperationEditor/AssetTradeEditorView.swift) |
| E4 | B | **Testi simili scritti in modo diverso:** "Nuovo asset…" e "Nuovo asset (copia)"; "Serve un altro conto" e "Per trasferire servono almeno due conti". | editor degli asset e dei trasferimenti |

### 2.6 Schermate a tutto schermo

| # | Pr. | Problema | Dove |
|---|---|---|---|
| F1 | M | **Icone grandi con misure fisse:** `.system(size: 64)` in onboarding e valuta, 56 nella copertura privacy, mentre il blocco usa `.largeTitle`. Tre misure diverse per lo stesso ruolo, e le prime due non seguono il Dynamic Type. | [OnboardingView.swift:130](../Packages/Features/Lock/OnboardingView.swift), [CurrencySetupView.swift:31](../Packages/Features/Lock/CurrencySetupView.swift), [LockScreen.swift:20](../Packages/Features/Lock/LockScreen.swift) |
| F2 | B | **Pulsanti principali con stili diversi:** `.borderedProminent` in onboarding e valuta, `.glass` per l'aggiunta rapida in Home. Con Liquid Glass l'equivalente di `.borderedProminent` è `.glassProminent`. | [OnboardingView.swift:97](../Packages/Features/Lock/OnboardingView.swift), [HomeFeature.swift:114](../Packages/Features/Home/HomeFeature.swift) |
| F3 | B | **"Scegli la valuta" mostra `dollarsign.circle` qualunque sia la valuta proposta:** un simbolo neutro come `banknote` andrebbe bene ovunque. | [CurrencySetupView.swift:30](../Packages/Features/Lock/CurrencySetupView.swift) |

### 2.7 Terminologia e grafici

| # | Pr. | Problema | Dove |
|---|---|---|---|
| L1 | M | **Tre nomi per la stessa cosa:** "Ultime operazioni" in Home (con dentro anche trasferimenti e asset), "Ultime movimentazioni" nel conto, "Movimenti" nell'asset. Anche lo stato vuoto "Nessuna operazione" si vede quando mancano anche i trasferimenti. | [HomeFeature.swift:152](../Packages/Features/Home/HomeFeature.swift), [AccountsFeature.swift:290](../Packages/Features/Accounts/AccountsFeature.swift) |
| L2 | B | **Grafici con altezze diverse** (220 e 200) e angoli scritti a mano: 8 nei tooltip, 10 nella griglia delle categorie, 8 nel catalogo. | [PeriodCharts.swift](../Packages/Features/History/PeriodCharts.swift) |
| L3 | B | **Ricerca su iOS con un campo proprio in vetro** invece di `.searchable`, mentre su Mac c'è quello di sistema. La scelta è motivata (§ 8.3), ma va provata con dettatura, VoiceOver e tastiera esterna. | [OperationListView.swift:24](../Packages/Features/History/OperationListView.swift) |

---

## 3. Proposta di intervento

Divisa in passi piccoli, ognuno con il suo commit, come per gli altri piani.

1. **Elenchi e navigazione su Mac (N1, N3):**
   - stile `.inset` per tutti gli elenchi su Mac, risolvendo le righe tagliate con l'altezza minima e non con `.sidebar`;
   - titoli specifici nei dettagli: "Operazione", "Trasferimento", "Acquisto" e così via.
2. **Toolbar (T1, T2, T3, T5):**
   - nel dettaglio asset, "Compra", "Vendi" e "Trasferisci" diventano un solo menu "Azioni", oppure vanno in una toolbar in basso su iPhone;
   - `ellipsis` al posto di `ellipsis.circle`;
   - nel dettaglio conto, il "+" degli asset diventa un'icona propria (es. `chart.line.uptrend.xyaxis`) oppure entra in un unico menu "+" con "Nuova operazione", "Compra asset" e "Aggiungi asset posseduto".
3. **Componenti condivisi (D1, R1, R2, R3):**
   - `CircleIcon(symbol:color:)` al posto delle 5 icone;
   - `DetailHeader` per le testate dei dettagli;
   - simboli distinti per acquisto, vendita e trasferimento di asset.
4. **Riepiloghi e testi (D2, L1, E4):** gli stessi termini e lo stesso ordine nell'elenco e nel dettaglio dei conti; un solo nome per l'elenco dei movimenti.
5. **Azioni sulle righe (T4):** scorrimento e menu contestuale in tutti gli elenchi dei movimenti.
6. **Editor e fogli (E1, E2, E3):**
   - conferma prima di scartare anche negli editor del catalogo;
   - misure dei fogli su Mac come costanti del DesignSystem;
   - "Totale" dell'acquisto con un campo normale.
7. **Rifiniture (F1–F3, R4, R5, L2):** icone con `@ScaledMetric`, stile `.glassProminent`, simbolo della valuta, e regole su avvisi ed errori e sul colore dei trasferimenti aggiunte a SPECIFICHE § 9.

Il passo 2, che sposta azioni nel dettaglio asset e nel dettaglio conto, cambia il funzionamento dell'app e non solo l'aspetto: va deciso prima di scrivere codice.
