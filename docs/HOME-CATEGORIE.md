# Home – regole per "Spese per categoria"

> Riferimento: miglioria **G2** in [MIGLIORIE-GRAFICHE.md](MIGLIORIE-GRAFICHE.md) e schermata *iPhone · Home proposta* della tavola di design. Il confronto con la media segue [CONFRONTO-MEDIA.md](CONFRONTO-MEDIA.md).
> Stato — 8 dicembre 2026: realizzato (`HomeModel.categoryRows(limit:)`, `HomeView`).

## Quante righe mostrare

| Situazione | Righe |
|------------|-------|
| iPhone | al massimo **4**: le prime 3 categorie + "Altre N categorie" |
| iPhone con le dimensioni di testo per l'accessibilità | al massimo **3**: le prime 2 + "Altre N categorie" |
| iPad in orizzontale e Mac | al massimo **8**: le prime 7 + "Altre N categorie" |

- Se le categorie non superano il limite, si mostrano tutte, senza riga di raggruppamento.
- Non compare mai una riga "Altre 1 categoria": con una sola categoria in più, quella si mostra al posto della riga di raggruppamento.

## Ordine e calcoli

- Le categorie si ordinano **per importo**, dalla più alta. A parità di importo si ordinano per nome.
- "Altre N categorie" mostra la **somma** delle categorie escluse e sta sempre **in fondo**.
- La lunghezza delle barre è relativa alla **categoria più alta** del mese, non al totale. Così le barre restano leggibili anche con molte categorie piccole.
- Gli acquisti di asset **non** si contano, come nelle Statistiche con "Includi investimenti" spento (miglioria S4).

## Interazioni

- **"Tutte"** in alto a destra apre le Statistiche del mese con l'elenco completo.
- **Tocco su una categoria**: apre i movimenti di quella categoria nel mese, sopra le Statistiche dello stesso mese: "Indietro" riporta alle Statistiche, qualunque fosse l'ultima vista dello Storico.
- **Tocco su "Altre N categorie"**: apre le Statistiche del mese, come "Tutte".

## Casi limite

- **Nessuna spesa nel mese:** una sola riga, "Nessuna spesa a dicembre", senza barre e senza "Tutte".
- **Mese non ancora finito:** si mostrano gli importi fino a oggi. Il confronto con la media resta nel riepilogo in alto, non nelle righe.
- **Mese concluso:** ogni riga mostra la variazione sulla media a destra della barra ("↑ 12%", "= media", "nuova"), come in [CONFRONTO-MEDIA.md](CONFRONTO-MEDIA.md).

## Accessibilità

- Ogni riga è un elemento unico per VoiceOver, per esempio "Casa, 650 euro, 49 per cento delle spese".
- La riga di raggruppamento si legge come "Altre 3 categorie, 184 euro".
- Le barre sono decorative (`accessibilityHidden`): l'informazione è già nel testo.

## Note di realizzazione

- **iPad in verticale:** le regole non lo nominano; mostra 4 righe, come iPhone. L'orientamento si ricava dalla forma dell'elenco (più largo che alto).
- **Tocco su una categoria:** apre nello Storico le Statistiche del mese e sopra i movimenti della categoria ("Spesa · Dicembre 2026"), con `AppRouter.showCategory(_:in:)`. Sempre lì, qualunque fosse l'ultima vista dello Storico: sul Mac la vista resta al centro. La Home non dipende dal modulo dello Storico, che contiene l'elenco dei movimenti.
- **"Tutte" e "Altre":** aprono il segmento Statistiche dello Storico sul mese mostrato in Home (`AppRouter.showStatistics(_:)`).
