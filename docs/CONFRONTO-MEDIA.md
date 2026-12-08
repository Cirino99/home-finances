# Confronto con la media degli ultimi 3 mesi

> Vale per: riepilogo della Home (G2), Statistiche su iPhone e iPad (S2, S3) e su Mac (M6), righe delle categorie in Home ([HOME-CATEGORIE.md](HOME-CATEGORIE.md)).
> Sostituisce il confronto con il solo mese precedente. Piano: [MIGLIORIE-GRAFICHE.md](MIGLIORIE-GRAFICHE.md).
> Stato — 8 dicembre 2026: realizzato per Home e Statistiche su iPhone e iPad. La tabella delle Statistiche su Mac arriva con M6.

## Regole di calcolo

1. **Periodo di riferimento:** i 3 mesi **completi** prima del mese mostrato. Il mese mostrato non entra mai nella media.
   - Esempio: per dicembre 2026 la media usa settembre, ottobre e novembre 2026.
2. **Mese in corso:** si confronta allo **stesso giorno del mese**.
   - Esempio: il 15 dicembre si confrontano le spese dall'1 al 15 dicembre con la media delle spese dall'1 al 15 di settembre, ottobre e novembre.
   - Se il mese ha meno giorni (per esempio il 31 confrontato con febbraio), si usa l'ultimo giorno di quel mese.
3. **Mese concluso:** si confronta il mese intero con la media dei 3 mesi interi.
4. **Categorie:** una categoria assente in uno dei 3 mesi conta **0** in quel mese. La media si fa sempre sul numero di mesi disponibili, non solo su quelli in cui la categoria compare.
5. **Poco storico:** i mesi disponibili sono quelli dal mese del primo movimento registrato in poi.
   - con 1 o 2 mesi disponibili, la media si fa su quelli;
   - con 0 mesi disponibili, il confronto **non si mostra**.
6. **Investimenti:** seguono l'interruttore "Includi investimenti" (S4). Lo stesso criterio vale sia per il mese mostrato sia per la media.
7. **Arrotondamento:** la variazione è `(valore − media) / media`, arrotondata all'intero. Se la media è 0 e il valore no, la categoria è "nuova".
8. **Vista Anno:** si confronta con l'**anno precedente**, non con una media.

## Soglie e testi

| Variazione | Testo | Colore |
|------------|-------|--------|
| tra −2% e +2% | **"= media"** | grigio secondario |
| sopra +2% | **"↑ 12%"** | rosso scuro per le uscite, verde scuro per le entrate |
| sotto −2% | **"↓ 20%"** | verde scuro per le uscite, rosso scuro per le entrate |
| media 0, valore > 0 | **"nuova"** | grigio secondario |
| nessun mese disponibile | nessun testo | – |

- La freccia e il segno vanno **sempre** scritti: il colore da solo non basta.
- I colori seguono G5: varianti chiare, scure e ad alto contrasto, con contrasto ≥ 4,5:1.

## Come mostrarlo

### Riepilogo (Home e Statistiche)

- Sotto il totale, una riga sola:
  - mese concluso: **"↓ 8% rispetto alla media degli ultimi 3 mesi"**;
  - mese in corso: **"↓ 8% rispetto alla media allo stesso giorno"**;
  - con meno mesi: **"rispetto alla media di 2 mesi"**.
- Toccando la riga si apre una spiegazione breve con i mesi usati e la loro media. Su Mac la stessa spiegazione compare come tooltip (`.help`).

### Righe delle categorie (iPhone e iPad)

- A destra della barra, testo breve: **"↑ 12%"**, **"↓ 20%"**, **"= media"**, **"nuova"**.
- VoiceOver legge la frase intera: "Spesa, 312 euro, 12 per cento sopra la media degli ultimi 3 mesi".

### Statistiche su Mac

- Il riepilogo mostra **"Rispetto alla media di 3 mesi"** con la variazione in percentuale e in euro.
- Nella tabella delle categorie ci sono due colonne:
  - **Media 3 mesi**: l'importo medio;
  - **Variazione**: il testo della tabella "Soglie e testi".
- Una terza colonna **Mese precedente** è facoltativa, nascosta di default e attivabile dal menu contestuale dell'intestazione.

## Note di realizzazione

- Una sola query restituisce, per categoria, i totali sommati sui mesi di riferimento, con lo stesso filtro sul giorno per il mese in corso: `OperationRepository.observeCategoryTotals(in:)` con un intervallo per mese.
- Il primo movimento registrato viene da `MovementRepository.observeFirstMovementDay()`: operazioni, trasferimenti, acquisti e vendite, trasferimenti di asset.
- I mesi di riferimento li sceglie `StatisticsPeriod.comparison(today:firstMovement:)` (`PeriodComparison`, in Core). Il valore del mese mostrato, fino a oggi se è in corso, usa `StatisticsPeriod.range(until:)`.
- Media e variazione si calcolano in `ComparisonTotals`, in Core, e da lì le leggono sia `StatisticsModel` sia `HomeModel`. Il piano le metteva in `StatisticsModel`, ma la Home non dipende dallo Storico: un tipo comune in Core dà lo stesso risultato senza legare i due moduli.
- Testi, colori e spiegazione in `ComparisonText` e `ComparisonLine` (DesignSystem).
- Test: `PeriodComparisonTests` e `ComparisonTotalsTests` (Core), `StatisticsModelTests` (Storico), `HomeModelTests` (Home). Coprono mese in corso, mese concluso, 0, 1 e 2 mesi di storico, categoria nuova, mese corto, soglia del 2%, investimenti inclusi ed esclusi, movimenti con data futura.

## Scelte non scritte nelle regole

- **Movimenti con data futura nel mese in corso:** il valore confrontato si ferma a oggi, come la media (regola 2). In Home anche le righe delle categorie si fermano a oggi. Nelle Statistiche l'elenco mostra il periodo intero, con i movimenti già registrati per i giorni dopo, e solo il confronto si ferma a oggi: per questo la variazione di una riga può non corrispondere all'importo mostrato finché quei giorni non arrivano.

- **Anno in corso:** come il mese in corso, si confronta con l'anno precedente fino alla stessa data. L'8 dicembre 2026 il riferimento è l'1 gennaio–8 dicembre 2025.
- **Anno con poco storico:** se il primo movimento è dopo la fine dell'anno precedente, il confronto non si mostra.
- **Un solo mese disponibile:** il testo dice "rispetto al mese precedente" invece di "rispetto alla media di 1 mese".
- **"nuova" nel riepilogo:** se nei mesi di riferimento non c'era nulla, la riga dice "Niente nei mesi prima da confrontare".
