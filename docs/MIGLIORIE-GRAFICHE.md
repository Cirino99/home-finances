# Migliorie grafiche e di esperienza utente – Home Finances

> Repository: `Cirino99/home-finances`, branch `develop`, commit `9a2e205`
> Data: 8 dicembre 2026
> Da leggere insieme alla tavola di design **"Home Finances – mockup attuale e miglioramenti UX"**:
>
> - pagina **iPhone**: in alto Home, Inserimento rapido e Storico (4 schermate); sotto, **Conti e Statistiche** (5 schermate);
> - pagina **Mac**: in alto finestra principale e Impostazioni (3 schermate); sotto, **Conti e Statistiche** (2 schermate).
>
> I mockup dello stato attuale sono ricostruiti dal codice: possono differire in qualche dettaglio da ciò che si vede sul dispositivo. Importi e nomi dei movimenti sono esempi inventati.
>
> Stato — 8 dicembre 2026: passi 1–6 e 7a–7b del § 6 sviluppati (G1, G5, S1, S4, G3, G2, S2, S3, C1, C4, M3, M1, M2). Dettagli e decisioni nel § 7.
> Regole collegate: [CONFRONTO-MEDIA.md](CONFRONTO-MEDIA.md) (confronto con la media degli ultimi 3 mesi, sostituisce il confronto col periodo precedente in G2, S2 e S3) e [HOME-CATEGORIE.md](HOME-CATEGORIE.md) (righe di "Spese per categoria" in Home).

## Sintesi

L'app usa già bene i componenti di sistema, il Dynamic Type, VoiceOver e la modalità scura. Le proposte puntano su quattro obiettivi:

1. **Registrare un movimento più in fretta.** È l'azione più frequente e oggi passa da un modulo completo.
2. **Far capire al primo sguardo come sta andando il mese**, non solo mostrarne i totali.
3. **Rispettare le Human Interface Guidelines di Apple su Liquid Glass**, che va usato solo per barre e controlli sopra il contenuto.
4. **Dare al Mac una struttura da app Mac**, invece di adattare quella dell'iPhone.

| # | Piattaforma | Schermata nella tavola | Priorità | Impegno |
|---|-------------|------------------------|----------|---------|
| G1 | iPhone/iPad | Home proposta | Alta | Basso |
| G2 | iPhone/iPad | Home proposta | Alta | Medio |
| G3 | iPhone/iPad | Inserimento rapido proposto | Alta | Medio |
| G4 | iPhone/iPad | Storico proposto | Media | Medio |
| G5 | Tutte | Home proposta, Storico proposto | Media | Basso |
| C1 | iPhone/iPad | Conti proposta, Dettaglio conto proposto | Media | Basso |
| C2 | iPhone/iPad | Conti proposta | Media | Medio |
| C3 | iPhone/iPad | Conti proposta | Bassa | Medio |
| C4 | iPhone/iPad | Dettaglio conto proposto | Media | Medio |
| S1 | iPhone/iPad | Statistiche proposte | Alta | Basso |
| S2 | iPhone/iPad | Statistiche proposte | Media | Basso |
| S3 | iPhone/iPad | Statistiche proposte | Media | Medio |
| S4 | Tutte | Statistiche proposte | Alta | Basso |
| S5 | Tutte | Statistiche proposte | Bassa | Basso |
| M1 | Mac | Mac · finestra principale proposta | Alta | Alto |
| M2 | Mac | Mac · finestra principale proposta | Media | Medio |
| M3 | Mac | Mac · Impostazioni proposte | Media | Medio |
| M4 | Mac | – | Bassa | Basso |
| M5 | Mac | Mac · Conti proposta | Media | Medio |
| M6 | Mac | Mac · Statistiche proposte | Media | Medio |

---

## 1. iPhone e iPad

### G1 – Un solo pulsante "Nuovo", fuori dalla lista · Alta

**Schermate:** *iPhone · Home oggi* (indicatori ① e ②) → *iPhone · Home proposta*.

**Oggi:**

- i pulsanti Entrata e Uscita sono in vetro (`.buttonStyle(.glass)`) dentro una riga della lista (`ActionButtons.swift:116`). Le HIG chiedono di non usare Liquid Glass nel livello del contenuto;
- esiste già un menu "+" nella toolbar della Home: le azioni di inserimento sono quindi in due punti;
- dagli altri tab non c'è un modo rapido per aggiungere un movimento.

**Proposta:**

- un solo pulsante "+" rotondo accanto alla tab bar, come accessorio della barra in basso. È raggiungibile col pollice e visibile da ogni tab;
- un tocco apre l'inserimento rapido (G3). Con una pressione prolungata, o da un menu, si sceglie trasferimento, acquisto o vendita;
- si tolgono Entrata e Uscita dalla lista.

**In SwiftUI:** `tabViewBottomAccessory` oppure un `ToolbarItem` in `.bottomBar`, con il menu già esistente (`NewItemMenu`).

### G2 – Una Home che racconta il mese · Alta

**Schermate:** *iPhone · Home oggi* (indicatore ④) → *iPhone · Home proposta*.

**Oggi:** il riepilogo è un elenco di tre numeri: entrate, uscite, saldo (`PeriodSummary.swift`).

**Proposta:**

- **Saldo del mese in evidenza**, grande, con sotto una barra che mostra quanta parte delle entrate è andata in uscite.
- **Una riga di contesto**, per esempio "Hai speso l'8% in meno di novembre". I totali del mese precedente si ottengono con la query già esistente (`observeTotals(for:)`) sul mese precedente.
- **Spese per categoria**: le prime tre o quattro categorie con importo e barra proporzionale, più una riga "Altre N categorie". I dati vengono da `observeCategoryTotals(for:)`, già usato dalle Statistiche.
- **Selettore del mese nella toolbar**, come pulsante con menu, al posto della riga con le frecce dentro la lista.
- **Ultimi movimenti** ridotti a uno o due, con il collegamento allo Storico.

### G3 – Inserimento rapido in un passo · Alta

**Schermata:** *iPhone · Inserimento rapido proposto*.

**Oggi:** l'editor è un modulo completo. Bisogna scegliere tipo, importo, categoria, conto e data anche quando servono solo importo e categoria.

**Proposta:**

- foglio con controllo segmentato **Uscita | Entrata** in alto, tra Annulla e Salva;
- **importo grande al centro**, inserito con un tastierino numerico nel foglio, con la virgola dei decimali;
- **categorie più usate come pulsanti a pillola**, ordinate per frequenza d'uso, più "Tutte…" per le altre;
- **conto, data e nota già compilati** (conto principale, oggi, nessuna nota), modificabili ma non obbligatori;
- **Salva** sempre attivo appena c'è un importo valido.

**Effetto atteso:** una spesa comune si registra con importo, una categoria e Salva, in pochi secondi.

**Note di realizzazione:**

- la frequenza delle categorie si ottiene con un `COUNT` sulle operazioni degli ultimi 90 giorni;
- l'editor completo resta per la modifica e per i casi meno comuni;
- su iPad il tastierino si può nascondere quando c'è una tastiera fisica.

### G4 – Storico più veloce da filtrare · Media

**Schermata:** *iPhone · Storico proposto*.

**Proposta:**

- **ricerca sempre visibile** sotto il titolo, invece che nascosta fino allo scorrimento;
- **filtri come pulsanti a pillola** (tipo, categoria, conto, mese). Quelli attivi sono pieni e hanno una ✕ per toglierli. Si vede subito che cosa si sta filtrando;
- **totale netto di ogni giorno** nell'intestazione della sezione;
- **Operazioni, Mesi, Anni** restano nel controllo segmentato.

### G5 – Icone, colori e contrasto · Media

**Schermate:** *iPhone · Home oggi* (indicatore ③) → *iPhone · Home proposta*, *iPhone · Storico proposto*.

**Oggi:**

- `CircleIcon` (`Icons.swift:17`) mette un simbolo bianco su un cerchio pieno. Con i colori chiari (giallo, menta, turchese) il contrasto è troppo basso;
- i colori di entrate, uscite, trasferimenti e investimenti (`Colors.swift`) non hanno varianti per "Aumenta contrasto".

**Proposta:**

- **icone su fondo tinto:** cerchio con il colore della categoria molto schiarito e simbolo nella stessa tinta molto scura. Il contrasto è sufficiente con qualunque colore e lo stile è vicino a quello delle app di sistema;
- **colori nel catalogo `Assets.xcassets`**, ciascuno con quattro varianti: chiaro, scuro, chiaro ad alto contrasto, scuro ad alto contrasto;
- **mai il colore da solo per distinguere** entrate e uscite: si mantengono il segno (+/−) e le icone.

### Altre migliorie per iPhone e iPad

- **Impostazioni:** oggi si aprono solo dalla Home. Su iPad, con la sidebar, conviene aggiungerle in fondo alla sidebar. Su iPhone possono restare nella Home.
- **Annuncio "PIN errato" a VoiceOver** con `AccessibilityNotification.Announcement`.
- **Tastierino del PIN:** il pulsante Cancella nascosto con `opacity(0)` va tolto anche dall'accessibilità (`.accessibilityHidden(!canDelete)`).
- **Icona dell'app:** rifarla con Icon Composer, con le varianti scura, tinta e trasparente previste dai sistemi con Liquid Glass.

---

## 2. Conti (iPhone e iPad)

La sezione è già solida:

- patrimonio diviso in liquidità e investimenti, con la sola cifra del saldo per chi non investe;
- dettaglio del conto con asset aperti e chiusi;
- conti archiviati in una sezione richiudibile;
- righe che si dispongono in verticale con le dimensioni di testo per l'accessibilità.

Le proposte la rendono più leggibile e più utile per capire l'andamento.

### C1 – Movimenti del conto dentro Conti · Media

**Schermate:** *iPhone · Conti oggi* → *iPhone · Dettaglio conto proposto*.

**Oggi:** "Vedi tutti nello Storico" (`AccountsFeature.swift`, `router.showHistory(account:)`) cambia tab. L'utente perde il punto in cui era e, per tornare al conto, deve ripassare dal tab Conti.

**Proposta:**

- il dettaglio del conto mostra i movimenti raggruppati per mese, con filtri a pulsante (Tutti, Entrate, Uscite, Trasferimenti);
- "Mostra tutti" apre l'elenco completo **nello stesso stack di Conti**, riusando `OperationListView` con il filtro per conto. "Indietro" riporta al conto;
- i trasferimenti hanno il segno rispetto al conto: "Verso Risparmi −200,00 €".

### C2 – Patrimonio con andamento · Media

**Schermate:** *iPhone · Conti oggi* (indicatore ③) → *iPhone · Conti proposta*.

**Oggi:** il patrimonio è un numero centrato, con sotto liquidità e investimenti in due righe.

**Proposta:**

- patrimonio grande, con la variazione degli ultimi 6 mesi ("+1.840 € in 6 mesi");
- grafico ad area del patrimonio negli ultimi 6 mesi, realizzabile con `AreaMark` e `LineMark` di Swift Charts;
- liquidità e investimenti in due riquadri affiancati sotto il grafico;
- nel dettaglio del conto, la stessa linea per il saldo del conto, con entrate e uscite del mese.

**Note di realizzazione:** il saldo alla fine di ogni mese si ricava dai movimenti con una somma cumulativa per mese. Per gli investimenti conviene usare l'ultimo prezzo noto di ogni mese dallo storico dei prezzi (`instrument_price`). Senza un prezzo nel mese, si usa il costo di carico.

### C3 – Icona e tipo per ogni conto · Bassa

**Schermate:** *iPhone · Conti oggi* (indicatore ②) → *iPhone · Conti proposta*.

**Oggi:** i conti si distinguono solo per il nome.

**Proposta:**

- un campo **tipo** sul conto: corrente, risparmio, contanti, carta, broker. Ogni tipo ha un'icona predefinita, con colore modificabile come per le categorie;
- il tipo compare sotto il nome. Per i conti con asset si vede anche la liquidità ("Broker · liquidità 1.230,00 €"), mentre a destra c'è il valore complessivo;
- le stesse icone compaiono nei menu degli editor e nei trasferimenti.

**Nota:** richiede una migrazione che aggiunge `kind` e `color` alla tabella `account`, con valori predefiniti per i conti esistenti.

### C4 – Sezione Investimenti · Media

**Schermate:** *iPhone · Conti oggi* (indicatore ①) → *iPhone · Conti proposta*.

**Oggi:** "Strumenti finanziari" è una riga isolata tra i conti e gli archiviati.

**Proposta:**

- una sezione **Investimenti** con valore totale, profitto o perdita in euro e in percentuale, e la riga **Strumenti** con il loro numero;
- la sezione compare solo se esiste almeno un asset;
- gli archiviati restano in fondo, richiudibili.

---

## 3. Statistiche (iPhone e iPad)

La sezione funziona:

- grafico a ciambella con il totale al centro ed etichette VoiceOver per ogni settore;
- elenco delle categorie con importo, percentuale e numero di movimenti;
- passaggio da mese ad anno e da uscite a entrate;
- export CSV del periodo.

Il problema principale è che la sezione è poco visibile. Seguono alcune scelte da rivedere sul contenuto.

### S1 – Statistiche come vista dello Storico · Alta

**Schermate:** *iPhone · Statistiche oggi* (indicatore ①) → *iPhone · Statistiche proposte*.

**Oggi:** ci si arriva solo dal pulsante nella toolbar di un mese o di un anno, dentro lo Storico (`StatisticsButton` in `HistoryFeature.swift`), cioè due livelli più in basso.

**Proposta:**

- **quarta voce del controllo segmentato** dello Storico: Operazioni, Mesi, Anni, **Statistiche**;
- collegamento anche dalla sezione "Spese per categoria" della Home proposta (G2), con "Tutte";
- su Mac una voce nella sidebar (M6).

### S2 – Meno controlli prima dei dati · Media

**Schermate:** *iPhone · Statistiche oggi* (indicatore ②) → *iPhone · Statistiche proposte*.

**Oggi:** tre controlli uno sopra l'altro (Mese/Anno, frecce del periodo, Uscite/Entrate) occupano metà dello schermo.

**Proposta:**

- **periodo in un unico pulsante con menu** ("Dicembre 2026 ▾"), che permette di scegliere mese o anno e il periodo;
- **Uscite/Entrate** accanto, sulla stessa riga;
- sotto, un riepilogo con il totale del periodo e la variazione sul periodo precedente ("↓ 8% su novembre").

### S3 – Barre ordinate e variazione · Media

**Schermate:** *iPhone · Statistiche oggi* (indicatore ④) → *iPhone · Statistiche proposte*.

**Oggi:**

- con più di 5–6 categorie i settori piccoli della ciambella non si confrontano;
- toccare una categoria non fa nulla;
- manca il confronto con il periodo precedente.

**Proposta:**

- **barre orizzontali ordinate** per importo: si confrontano a colpo d'occhio, e le lunghezze sono relative alla categoria più alta;
- per ogni categoria la **variazione sul periodo precedente** con freccia e testo ("↑ 12%", "↓ 20%", "= nov", "nuova"), mai solo con il colore;
- **ogni riga si apre** sui movimenti di quella categoria nel periodo, riusando il filtro per categoria che esiste già;
- la ciambella può restare come vista alternativa, raggruppando sotto "Altro" le categorie sotto il 4%.

**Note di realizzazione:** i totali del periodo precedente si ottengono con una seconda chiamata a `observeCategoryTotals(for:)`. La variazione si calcola in `StatisticsModel`.

### S4 – Investimenti esclusi di default · Alta

**Schermate:** *iPhone · Statistiche oggi* (indicatore ③) → *iPhone · Statistiche proposte*.

**Oggi:** gli acquisti di asset compaiono tra le uscite come una categoria. Nel mockup "oggi" pesano il 19,9% e portano le uscite da 1.326,40 € a 1.656,40 €. Le spese reali sembrano più alte di quanto siano.

**Proposta:**

- un interruttore **"Includi investimenti"**, spento di default, con l'importo escluso accanto ("330,00 €");
- con l'interruttore acceso, gli acquisti compaiono come una categoria distinta, nel colore degli investimenti;
- la stessa scelta vale per il report CSV del periodo.

**Nota:** la regola "gli acquisti contano come uscite" resta nel saldo del mese e dei conti, dove è corretta perché la liquidità diminuisce. Cambia solo il modo in cui le statistiche ripartiscono le spese.

### S5 – Colori delle categorie predefinite · Bassa

**Schermata:** *iPhone · Statistiche proposte*.

**Oggi:** in `DefaultData.swift` la categoria di uscita **Spesa** è verde, il colore delle entrate. **Altro** è grigio sia tra le entrate sia tra le uscite.

**Proposta:**

- nessuna categoria di uscita predefinita in verde. Per Spesa, per esempio, un verde oliva più scuro o un'altra tinta;
- colori diversi per i due "Altro", o un'icona diversa;
- vale solo per i nuovi database: le categorie esistenti restano come le ha scelte l'utente.

---

## 4. Mac

### M1 – Una finestra a tre colonne · Alta

**Schermate:** *Mac · finestra principale oggi* (indicatori ① e ②) → *Mac · finestra principale proposta*.

**Oggi:**

- la sidebar dei tab (Home, Storico, Conti) porta a colonne affiancate a mano (`SplitNavigation.swift`). Il divisore è personalizzato (`ColumnResizeHandle.swift`) e non funziona con tastiera e VoiceOver;
- nel dettaglio c'è un pulsante "Indietro" con chevron nella toolbar: è un'abitudine di iOS;
- le schermate sono quelle dell'iPhone, allargate.

**Proposta:**

- un unico `NavigationSplitView` a tre colonne, come Mail o Note:
  - **sidebar:** Riepilogo, Movimenti, Statistiche; una sezione **Conti** con il saldo di ognuno; una sezione **Investimenti** con gli Strumenti; in fondo il **patrimonio totale**;
  - **colonna centrale:** il contenuto della sezione scelta;
  - **colonna destra:** il dettaglio dell'elemento selezionato, come **inspector** (`.inspector`), apribile e chiudibile dalla toolbar;
- niente pulsante "Indietro": è la selezione a guidare il dettaglio. Da un conto nella sidebar si vedono i suoi movimenti al centro.

### M2 – I movimenti in una tabella · Media

**Schermata:** *Mac · finestra principale proposta*.

**Proposta:**

- `Table` con le colonne **Data, Descrizione, Categoria, Conto, Importo**, ordinabili con un clic sull'intestazione e ridimensionabili;
- **importi allineati a destra** con cifre a larghezza fissa (`.monospacedDigit()`);
- sopra la tabella, **totali del mese** (entrate, uscite, saldo) e **filtri per tipo**;
- **toolbar:** mese precedente e successivo, **+ Nuovo**, campo di **ricerca** (`.searchable`), pulsante dell'inspector;
- **interazioni da Mac:**
  - doppio clic apre la modifica in un foglio;
  - ⌫ elimina (`onDeleteCommand`, già presente);
  - menu contestuale con il clic destro;
  - selezione multipla per eliminare o esportare più righe.

### M3 – Impostazioni nella finestra standard del Mac · Media

**Schermate:** *Mac · finestra principale oggi* (indicatore ③) → *Mac · Impostazioni proposte*.

**Oggi:** le Impostazioni sono un `Window` separato con navigazione a pagine e pulsante "Indietro".

**Proposta:**

- scena `Settings` con un `TabView` e i riquadri **Generale, Sicurezza, Dati, Conti, Categorie** come schede nella toolbar;
- il titolo della finestra è quello del riquadro scelto. Niente navigazione all'interno;
- nel riquadro **Sicurezza**:
  - Touch ID con un interruttore;
  - blocco per inattività con un menu a comparsa (1, 5, 15, 30 minuti);
  - "Cambia PIN…" come pulsante che apre un foglio;
  - una nota che spiega che l'app si blocca anche con lo stop e con il blocco dello schermo;
- nel riquadro **Dati**:
  - inclusione nei backup di Time Machine;
  - export e import, che restano anche nel menu Archivio;
- nei riquadri **Conti** e **Categorie**: un elenco con i pulsanti + e − sotto, e la modifica in un foglio.

### M4 – Controlli nativi · Bassa

- **Date:** `DatePicker` in stile `.field` o `.stepperField` al posto del calendario personalizzato (`DateField.swift`). Accetta anche l'inserimento da tastiera.
- **Sblocco:** al posto del tastierino tondo da iPhone, i sei pallini con l'inserimento da tastiera e il pulsante Touch ID. Oppure un `SecureField` centrato.

### M5 – Conti nella sidebar · Media

**Schermata:** *Mac · Conti proposta*.

**Proposta:**

- i conti sono voci della sidebar, con il saldo accanto. Selezionarne uno mostra il conto al centro:
  - saldo ed entrate e uscite del mese;
  - grafico del saldo negli ultimi 12 mesi;
  - tabella dei movimenti del conto con la colonna **Saldo**, che mostra il saldo dopo ogni movimento, come in un estratto conto;
- l'**inspector** a destra mostra i dettagli del conto (tipo, valuta, saldo iniziale, numero di movimenti) con **Modifica conto…** e **Archivia conto**;
- **Trasferisci…** e **+ Nuovo** nella toolbar usano il conto selezionato come predefinito.

**Nota:** la colonna Saldo si calcola con una somma cumulativa ordinata per data e creazione: una window function `SUM(...) OVER (ORDER BY date, created_at, id)` in SQLite.

### M6 – Statistiche nella sidebar · Media

**Schermata:** *Mac · Statistiche proposte*.

**Proposta:**

- **Statistiche** come voce della sidebar;
- **toolbar:** Mese/Anno, frecce e nome del periodo, Uscite/Entrate, Esporta CSV…;
- **riepilogo:** totale del periodo, variazione sul precedente (in percentuale e in euro), media degli ultimi 12 mesi, casella "Includi investimenti";
- **due riquadri affiancati:** le categorie in barre ordinate con la variazione (S3) e l'andamento di entrate e uscite negli ultimi 12 mesi;
- **tabella** delle categorie con le colonne Movimenti, Importo, Quota, periodo precedente e Variazione, ordinabili. Il doppio clic apre i movimenti della categoria.

---

## 5. Indicazioni comuni

- **Liquid Glass solo per barre e controlli sopra il contenuto** (tab bar, toolbar, pulsante "+"). Dentro liste e schede si usano gli stili standard (`.bordered`, `.borderedProminent`) e i materiali normali.
- **Un solo modo per ogni azione principale:** un pulsante per aggiungere, un posto per le impostazioni, una ricerca.
- **Prima il significato, poi i numeri:** barre, confronti e categorie aiutano a capire il mese più di tre totali.
- **Accessibilità nel disegno:**
  - contrasto di almeno 4,5:1 anche per le icone delle categorie;
  - aree toccabili di almeno 44 pt;
  - varianti dei colori per "Aumenta contrasto";
  - nessuna informazione affidata solo al colore.

---

## 6. Ordine di intervento consigliato

1. **G1 e G5:** pulsante "+" fuori dalla lista e icone leggibili. Poco codice, effetto immediato, risolve il problema principale con le HIG.
2. **S1 e S4:** Statistiche visibili nello Storico e investimenti esclusi di default. Sono interventi piccoli, e il secondo corregge un'informazione che oggi trae in inganno.
3. **G3:** inserimento rapido. È il miglioramento più sentito nell'uso quotidiano.
4. **G2, S2 e S3:** Home con barra e categorie, Statistiche con meno controlli, barre ordinate e variazione. Le query esistono già: va solo aggiunto il periodo precedente.
5. **C1 e C4:** movimenti del conto dentro Conti e sezione Investimenti.
6. **M3:** Impostazioni del Mac come scena `Settings`.
7. **M1, M2, M5 e M6:** finestra a tre colonne con tabelle, conti e statistiche nella sidebar. È l'intervento più grande: conviene farlo insieme alla rimozione di `SplitNavigation` e `ColumnResizeHandle` per il Mac.
8. **C2, C3 e S5:** andamento del patrimonio, tipi di conto (richiede una migrazione) e colori predefiniti.
9. **G4 e M4**, e il resto.

Ogni punto va provato in chiaro e in scuro, con le dimensioni di testo per l'accessibilità e con VoiceOver, come prevede `docs/RILASCIO.md`.

---

## 7. Stato della realizzazione

| Passo | Punti | Stato | Commit |
|-------|-------|-------|--------|
| 1 | G1, G5 | fatto | `bba794e` |
| 2 | S1, S4 | fatto | `6a1ca12` |
| 3 | G3 | fatto | `54afa53` |
| 4 | G2, S2, S3 | fatto | `1f96806` |
| 5 | C1, C4 | fatto | `97f0a95` |
| 6 | M3 | fatto | `039c84a` |
| 7a | M1: sidebar e colonne del Mac | fatto | `fb2825b` |
| 7b | M2: Movimenti in tabella, inspector | fatto | `3b3a361` |
| 7c | M5: conti del Mac | fatto | `f24ea75` |
| 7d | M6, e via Mesi e Anni dai Movimenti del Mac | fatto | `5bb4b03` |
| 8a | S5, C3: colori predefiniti, tipo e colore del conto | fatto | `0ee3f35` |
| 8b | C2: patrimonio con andamento | fatto | `b38ea5a` |
| 9a | G4: Storico con periodo, filtri e totale del giorno | fatto | `6c09178` |
| 9b | M4, accessibilità del PIN, Impostazioni nella sidebar dell'iPad | fatto | `45dffed` |

### 7.1 Decisioni prese durante lo sviluppo

**G1 – Pulsante "Nuovo"**
- Il "+" è l'accessorio della tab bar (`tabViewBottomAccessory`), una barra "Nuovo movimento" e non un cerchio accanto alla tab bar: il cerchio non ha un'API di sistema.
- L'accessorio c'è solo con la tab bar in basso (iPhone, iPad stretto). Su iPad a tutto schermo e su Mac resta il "+" nella toolbar (`NewItemToolbarItem`).
- Un tocco apre una nuova operazione; la pressione prolungata propone entrata, uscita o trasferimento. Acquisti e vendite partono da un conto e restano nel menu "+" del suo dettaglio.
- `ActionButtonRow` passa da `.glass` a `.bordered`: il vetro non sta dentro gli elenchi.

**G5 – Icone e colori**
- `CircleIcon`: fondo molto chiaro e simbolo scuro della stessa tinta (al contrario in modalità scura), con più distanza con "Aumenta contrasto".
- I colori di entrate, uscite, trasferimenti e investimenti hanno le quattro varianti nel codice (`Colors.swift`), non in un asset catalog.

**S1 e S4 – Statistiche**
- Le Statistiche sono la quarta vista dello Storico. Il pulsante resta nelle viste di un mese e di un anno.
- "Includi investimenti" è spento di default e ricordato tra un'apertura e l'altra (`@AppStorage`). Vale anche per le vendite tra le entrate e per il report CSV, dove gli esclusi compaiono in una riga sotto il totale. Il saldo del report li conta sempre.

**G3 – Inserimento rapido**
- È l'editor di ogni nuova operazione su iPhone e iPad; la modifica e il Mac usano ancora il modulo completo.
- Conto proposto: l'ultimo usato. Categoria proposta: l'ultima usata del tipo, anche cambiando tipo.
- Categorie a pulsante: le 5 più usate negli ultimi 90 giorni, poi le altre nell'ordine dell'elenco; una scelta da "Tutte…" va in testa.
- Con una tastiera fisica il tastierino sparisce e l'importo si scrive con i tasti.

**G2, S2, S3 – Home e Statistiche**
- Il confronto è con la media degli ultimi 3 mesi, o con l'anno precedente: [CONFRONTO-MEDIA.md](CONFRONTO-MEDIA.md).
- Le righe di "Spese per categoria" seguono [HOME-CATEGORIE.md](HOME-CATEGORIE.md).
- Il mese della Home e il periodo delle Statistiche si scelgono da un menu (corrente, precedente, successivo, ultimi 12 mesi o 5 anni).
- Nelle Statistiche il riepilogo compare solo se il periodo ha qualcosa da mostrare; un periodo vuoto ha solo il messaggio "Nessuna uscita" o "Nessuna entrata".
- Le Statistiche usano solo le barre ordinate: la ciambella non resta come vista alternativa.
- Una categoria delle Statistiche apre i suoi movimenti nel periodo ("Spesa · Dicembre 2026"), anche per un anno: il filtro dei movimenti accetta un mese o un anno (`MovementQuery.period`).
- Gli ultimi movimenti in Home sono 2.

**C1 e C4 – Conti**
- I movimenti del conto stanno dentro Conti: nel dettaglio gli ultimi 10 del filtro scelto (Tutti, Entrate, Uscite, Trasferimenti), raggruppati per mese, e "Mostra tutti" apre l'elenco completo a pagine nello stesso stack, con lo stesso filtro. "Vedi tutti nello Storico" non c'è più, e con lui il filtro per conto passato dal router allo Storico.
- Non si riusa `OperationListView`: apre i dettagli nel percorso dello Storico e legherebbe Conti a quel modulo. La parte comune, filtri, ricerca e pagine, è in `MovementPager` (Core), usato sia dallo Storico sia da Conti; le righe sono `MovementRow` del DesignSystem.
- Nei movimenti di un conto i trasferimenti hanno titolo e segno visti dal conto: "Verso Risparmi −200,00 €", "Da Conto principale +200,00 €". Nello Storico, anche filtrato per conto, il titolo resta "Conto A → Conto B".
- Filtri a pillola: componente `FilterPills` del DesignSystem, con fondo tinto, bordo e grassetto per quello attivo, e area toccabile di 44 punti. Servirà anche allo Storico (G4).
- Toolbar del dettaglio su iPhone: "Trasferisci" e, per i conti attivi, un menu "…" con Compra asset e Aggiungi asset posseduto. Su iPad e Mac resta il "+".
- Sezione Investimenti solo con almeno un asset: valore, profitto non realizzato in euro e in percentuale, "Strumenti" con il numero. Senza asset resta la riga "Strumenti finanziari". Il riquadro del patrimonio in alto cambia con C2.

**M3 – Impostazioni del Mac**
- Scena `Settings` con i riquadri Generale, Sicurezza, Dati, Conti e Categorie (`MacSettingsView`); l'ultimo aperto viene ricordato. ⌘, e "Impostazioni…" li dà il sistema; "Blocca" (⌃⌘L) resta subito dopo nel menu dell'app.
- Il backup di sistema sta in Dati, con export e import, e non in Sicurezza come nel design: Sicurezza resta per sblocco, blocco per inattività e PIN.
- Generale ha solo Valuta e la nota sulla privacy. Versione e licenze sono nella finestra standard "Informazioni su Home Finances", con le licenze nei Crediti (`ThirdPartyCredits`). Su iPhone e iPad le Impostazioni non cambiano.
- Conti e Categorie su Mac: elenco con selezione, + e − sotto, doppio clic o "Modifica…" per l'editor in un foglio, ⌫ per rimuovere. Il + delle categorie chiede il tipo. La stessa forma vale per "Gestisci conti" aperto dal tab Conti sul Mac.
- "Cambia PIN…" apre un foglio con "Annulla".

**Passo 7 – Mac (M1, M2, M5, M6), in quattro sotto-passi**
- 7a struttura, 7b Movimenti in tabella, 7c Conti, 7d Statistiche; prova sul Mac dopo ognuno.
- Statistiche su Mac: riepilogo con la sola media di 3 mesi, in percentuale e in euro ([CONFRONTO-MEDIA.md](CONFRONTO-MEDIA.md)); niente media di 12 mesi.
- Inspector aperto di default e ricordato tra i riavvii. Nella tabella dei movimenti, con più righe selezionate si può eliminare (una conferma) ed esportare la selezione in CSV.

**7a – Sidebar e colonne**
- `NavigationSplitView` con la sidebar al posto dei tab, solo sul Mac (`MacMainView`): Riepilogo (la Home), Movimenti (lo Storico), Statistiche, i conti attivi con il saldo, gli archiviati con un saldo in una sezione richiudibile, Strumenti, e il patrimonio (o il saldo totale, senza asset) in fondo.
- La voce scelta non ha uno stato suo: è il router (tab, segmento dello Storico, percorso di Conti). Così ⌘1/⌘2/⌘3, "Tutte" e le categorie in Home, "Mostra tutti" portano alla voce giusta senza codice in più.
- Le destinazioni di Storico e Conti sono viste comuni (`HistoryDestination`, `AccountsDestination`), usate dai tab e dal Mac. Sul Mac un conto o gli strumenti si aprono in `MacAccountsView`, le Statistiche in `MacStatisticsView`, entrambe con il proprio stack e "Indietro".
- Lo Storico sul Mac non ha più il segmento Statistiche. In 7a i Movimenti sono ancora lo Storico a due colonne; tabella e inspector arrivano con 7b, e con loro sparisce `ColumnResizeHandle`.

**7b – Movimenti in tabella e inspector**
- Sul Mac lo Storico è un solo stack con i segmenti Operazioni, Mesi, Anni nella toolbar. Operazioni è la tabella di un mese alla volta (`MacMovementsView`, `MovementTableModel`); Mesi e Anni sono le viste di sempre e aprono il periodo nello stesso stack. Mesi e Anni restano finché le Statistiche non li sostituiscono, in 7d.
- Ricerca su tutti i periodi, con la data completa e i totali di tutti i risultati (numero, entrate, uscite); l'ambito "Solo <mese>" la riporta al mese. I risultati arrivano a pagine con `MovementPager`.
- Inspector con il dettaglio del movimento. I quattro dettagli (operazione, trasferimento, acquisto o vendita, trasferimento di asset) usano un contenitore comune, `MovementDetail` (PULIZIA-CODICE § 2.1), con lo stile pagina per iPhone, iPad e gli stack del Mac, e lo stile inspector: niente titolo né toolbar, testata compatta, Modifica… ed Elimina in fondo.
- Più righe selezionate: eliminazione con una conferma ed export CSV della selezione (`DataTransferRequest.exportMovements`).
- `SplitNavigation` serve solo a iPhone e iPad; `ColumnResizeHandle` è eliminato.

**7c – Conti del Mac**
- Il conto scelto nella sidebar è un estratto conto (`MacAccountView`): testata con saldo (o valore totale e liquidità), entrate e uscite del mese; grafico della liquidità a fine mese degli ultimi 12 mesi; tabella dei movimenti con la colonna Saldo. Il grafico disegna solo la liquidità: il valore degli asset nel tempo arriva con C2, che aggiungerà la valutazione a `observeBalanceHistory(account:)`.
- Per i conti con asset, "Movimenti | Asset" nella toolbar, ricordato per conto. Le pagine aperte (un asset, uno strumento) si sfogliano con le frecce ‹ › e ⌘[ ⌘], senza "Indietro" con il testo.
- Inspector: il movimento o l'asset scelto, altrimenti il conto con Modifica conto… e Rimuovi conto…; Esc toglie la selezione.
- Le azioni del conto passano dal router (`AccountAction`) e le esegue la radice con lo stesso editor e la stessa rimozione di Gestisci conti (`AccountRemoval`, estratto da `CatalogViews.swift`). Le stesse voci sono nel menu contestuale della sidebar e nel menu Conto.
- `MovementTableRow` e `MovementTotals` sono passati nel DesignSystem: li usano la tabella dei Movimenti e quella del conto, che vede i trasferimenti dal conto.

**7d – Statistiche del Mac**
- `StatisticsModel` è in un file suo, separato dalla vista (PULIZIA-CODICE § 3); le letture comuni a iPhone, iPad e Mac sono in `StatisticsObservations`. Le Statistiche del Mac sono `MacStatisticsView`, con lo stesso modello.
- Toolbar: Mese | Anno, ‹ periodo ›, Uscite | Entrate, Esporta CSV…. Il periodo è un menu con il periodo corrente e gli ultimi 12 mesi o 5 anni, come su iPhone.
- Riepilogo: totale, variazione sulla media in percentuale e in euro ("↓ 8% (−115,30 €)"), la media stessa ("Media 3 mesi", o l'anno precedente), e la casella "Includi investimenti" con l'importo. La spiegazione del confronto è nel tooltip.
- Due riquadri: le categorie in barre con la variazione (un clic apre i movimenti) e l'andamento di entrate e uscite: i 12 mesi fino a quello mostrato, o i mesi dell'anno. Dopo la prova, l'andamento e le tabelle di mesi e anni seguono "Includi investimenti" (`observeMonthlyTotals(year:includingInvestments:)`), come il resto delle Statistiche; i segmenti Mesi e Anni contano sempre acquisti e vendite.
- Tabella delle categorie con Movimenti, Importo, Quota, Media 3 mesi (o l'anno precedente) e Variazione, ordinabili; "Mese precedente" (o "Anno precedente") è una colonna facoltativa, nascosta di default, che si mostra dal menu delle intestazioni. Colonne e larghezze restano come le si lascia. Doppio clic: i movimenti della categoria nello stesso stack.
- Vista Anno: sopra la tabella Categorie | Mesi | Anni. Mesi ha i mesi dell'anno fino a quello in corso con entrate, uscite e saldo, e il doppio clic apre quel mese nei Movimenti (`AppRouter.showMovements(in:)`); Anni ha tutti gli anni, e il doppio clic mostra i mesi di quell'anno.
- I Movimenti del Mac non hanno più i segmenti Mesi e Anni: resta solo la tabella con l'inspector. Su iPhone e iPad lo Storico non cambia.

**Passo 8, in due sotto-passi:** 8a S5 e C3, 8b C2.

**8a – Colori predefiniti, tipo e colore del conto**
- S5: Spesa gialla, "Altro" tra le entrate menta; "Altro" tra le uscite resta grigio. Solo per i database nuovi.
- Tipi: Corrente, Risparmio, Contanti, Carta, Broker, Altro (`AccountKind`), ognuno con un simbolo e un colore proposto. Il colore si sceglie dalla tavolozza delle categorie.
- Migrazione nuova `v2`, la `v1` non si tocca: `kind` NOT NULL con CHECK sui valori e default `checking`, `color` NOT NULL con default `blue`. I conti con almeno una riga in `asset`, anche chiusa, diventano Broker.
- Import (§ 10.4): un file v1 si accetta e si migra; in un file v2 un tipo sconosciuto rende il file non valido. Un colore sconosciuto prende quello del tipo, come per le categorie.
- Righe dei conti: icona del tipo (`AccountIcon`, il cerchio delle categorie), nome e tipo; con asset a destra il valore complessivo e sotto "Broker · liquidità …". Nei menu degli editor e dei trasferimenti `AccountLabel`, con il simbolo del tipo.

**8b – Patrimonio con andamento**
- Il calcolo sta in `BalanceHistory`, come previsto in 7c: `observeBalanceHistory(account:)` accetta `nil` per tutti i conti (senza i trasferimenti, che si annullano) e porta con sé gli asset (`AssetValuation`): movimenti, trasferimenti di quote e storico dei prezzi. `monthEndNetWorth` e `netWorthTrend` danno i punti e la variazione.
- Valutazione a fine mese: le quote di quel giorno per l'ultimo prezzo noto fino a quel giorno; il costo di carico solo per un asset senza nessun prezzo fino ad allora. Non "nessun prezzo nel mese": un mese senza aggiornamenti varrebbe il costo e il grafico salterebbe, e il mese in corso non tornerebbe con il valore in testata. Arrotondato asset per asset, come `AssetHolding.value`.
- Asset già posseduti (carichi): contano da sempre, come il saldo iniziale di un conto, così il giorno del carico il patrimonio non salta e la variazione "in N mesi" mostra solo movimenti veri e variazioni di prezzo. Prima della data del carico valgono l'ultimo prezzo noto fino a quel giorno se c'è, altrimenti il prezzo del giorno del carico o il primo registrato dopo; senza nessun prezzo il valore del carico stesso. Il prezzo medio del carico serve solo al profitto. Gli acquisti normali restano come sono: spostano denaro tra liquidità e investimenti.
- Il tooltip di un mese dice come sono valutati gli asset senza un prezzo di quel mese ("1 asset valutato al prezzo del giorno del carico", "2 asset valutati al costo di carico").
- Un solo componente, `NetWorthCard` con `NetWorthChart` (DesignSystem), e un solo modello, `NetWorthModel` (Core): Conti su iPhone e iPad (6 mesi, senza assi), dettaglio del conto (6 mesi, con entrate e uscite del mese), Riepilogo del Mac (12 mesi, con gli assi). Il grafico del conto del Mac usa `NetWorthChart`.
- Il totale in fondo alla sidebar del Mac è un pulsante: `AppRouter.showNetWorth()` apre il Riepilogo e lo fa scorrere fino al riquadro.
- Variazione: patrimonio alla fine del mese in corso meno quello alla fine del mese prima della finestra ("+1.840,00 € in 6 mesi", "Invariato in 6 mesi").

**Passo 9, in due sotto-passi:** 9a G4, 9b M4 con le migliorie del PIN e dell'iPad.

**9a – Storico più veloce da filtrare**
- Su iPhone e iPad resta il menu Filtri della toolbar, che dopo la prova è piaciuto più delle pillole, con in più il Periodo. Le etichette dei filtri sopra l'elenco (prima solo "Conto: …") sono tolte: i filtri attivi si vedono dal numero sul pulsante e dai valori nel menu. Il menu ha una riga per filtro con icona e valore scelto, che apre le sue scelte (`Picker` in stile `.menu`): resta corto con qualunque numero di categorie. Accanto all'icona del pulsante il numero dei filtri attivi (`activeFilterCount`): `ToolbarItem` non ha `badge`, e nella toolbar di un `Label` resta solo il simbolo. Le pillole (`MenuPill`, DesignSystem: spente "Nome ▾", accese piene con il valore e la ✕) sono solo sul Mac, nella prima riga dei movimenti di una categoria e nei Movimenti.
- Periodo: Tutti, gli ultimi 4 mesi, "Scegli mese…" e "Scegli anno…" su tutti i mesi e gli anni con movimenti (`observeMovementMonths`). Non c'è in "Operazioni del mese", dove il periodo è quello della vista; c'è nei movimenti di una categoria, anche su Mac.
- Totale netto del giorno nell'intestazione, da `observeDayTotals` con gli stessi filtri dell'elenco e senza pagine: completo anche quando il giorno continua nella pagina dopo. Operazioni e acquisti e vendite di asset; trasferimenti solo con il filtro per conto; nessun totale con i soli trasferimenti senza conto.
- Movimenti del Mac: pillole Categoria e Conto accanto ai filtri per tipo; il periodo resta quello della toolbar. Totali e filtri stanno su una riga se c'è spazio; altrimenti i filtri vanno sotto entrate, uscite e saldo (e scorrono, se nemmeno lì bastano).
- Il campo di ricerca non usa più `glassEffect`: ha il fondo dei campi di sistema.

**9b – Controlli nativi e rifiniture**
- Data sul Mac: il `DatePicker` di sistema, come su iPhone e iPad: si scrive da tastiera e un clic apre il calendario di sistema. Graficamente meno curato del calendario dell'app, ma coerente con macOS e più pratico. Un pulsante calendario accanto al campo è stato scartato: con il calendario del campo i calendari diventavano due. `CalendarPicker`, `MonthGrid` e il giorno della settimana sono eliminati; resta `Day.adding(days:)`, usato dai test di prestazione.
- PIN sul Mac: `PINEntryView` senza tastierino, con i pallini, "Digita il PIN con la tastiera" e l'accessorio (Touch ID). Vale per sblocco, creazione e cambio del PIN.
- Accessibilità: annuncio VoiceOver per il PIN errato e per il blocco dopo troppi tentativi; il tasto Cancella invisibile è nascosto anche a VoiceOver.
- Sblocco: la `TimelineView` che aggiorna ogni secondo c'è solo durante l'attesa (`lockedUntil` presente) (code review P4). Onboarding: gli errori nel log con privacy `.private` (code review S5).
- iPad: le Impostazioni in fondo alla sidebar (`tabViewSidebarBottomBar`); con la tab bar stretta resta l'ingranaggio nella Home. Con la sidebar chiusa nella barra in alto si riapre dal suo pulsante.
