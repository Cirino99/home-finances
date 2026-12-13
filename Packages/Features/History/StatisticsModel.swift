import Core
import Foundation
import Observation

/// Statistiche (§ 8.10): entrate o uscite di un mese o di un anno, divise per categoria, con il confronto con la
/// media degli ultimi 3 mesi o con l'anno precedente (MIGLIORIE-GRAFICHE S2, S3; `docs/CONFRONTO-MEDIA.md`).
@MainActor
@Observable
final class StatisticsModel {
    enum Granularity: Hashable {
        case month
        case year
    }

    /// Mesi e anni proposti nel menu del periodo.
    static let recentMonthCount = 12
    static let recentYearCount = 5

    /// Il mese resta anche guardando un anno: tornando al mese si ritrova quello di prima, nell'anno scelto.
    private(set) var month: YearMonth
    var granularity: Granularity
    var kind: OperationKind = .expense
    /// Acquisti e vendite di asset tra le categorie: spento di default, perché non sono spese né guadagni
    /// (MIGLIORIE-GRAFICHE S4). La vista lo tiene allineato alla preferenza salvata.
    var includesInvestments = false
    private(set) var totals: [CategoryTotal] = []
    /// Con il periodo in corso, gli stessi totali fino a oggi: il valore da confrontare con la media allo stesso
    /// giorno. Le righe mostrano il periodo intero, con i movimenti già registrati per i giorni dopo.
    private(set) var comparedTotals: [CategoryTotal] = []
    /// I giorni di `comparedTotals`: finché non sono quelli di `comparedRange`, il confronto aspetta.
    private var comparedTotalsRange: DayRange?
    /// Totali per categoria sommati sui periodi di `comparison`, da cui medie e variazioni.
    private(set) var comparisonTotals: ComparisonTotals?
    /// Il primo movimento registrato: da lì parte lo storico della media.
    private(set) var firstMovement: Day?
    /// Solo sul Mac: i totali del periodo precedente, per la colonna facoltativa della tabella (M6).
    private(set) var previousTotals: [CategoryTotal] = []
    /// Il periodo di `previousTotals`: finché non è `period.previous`, la colonna resta vuota.
    private var previousTotalsPeriod: StatisticsPeriod?
    /// Solo sul Mac: entrate e uscite di ogni mese e di ogni anno, per l'andamento e le tabelle della vista Anno (M6).
    private(set) var monthlyTotals: [MonthTotals] = []
    private(set) var yearlyTotals: [YearTotals] = []
    private(set) var currency: String?
    private(set) var hasLoaded = false
    private(set) var loadFailed = false

    private let repositories: HistoryRepositories
    private let today: Day

    private var currentMonth: YearMonth {
        today.yearMonth
    }

    init(period: StatisticsPeriod, repositories: HistoryRepositories, now: Date = Date(), calendar: Calendar = .current) {
        today = Day(containing: now, calendar: calendar)
        let current = today.yearMonth
        self.repositories = repositories
        month = current
        granularity = .month
        show(period)
    }

    /// La vista riavvia la lettura quando cambia.
    var period: StatisticsPeriod {
        switch granularity {
        case .month: .month(month)
        case .year: .year(month.year)
        }
    }

    var title: String {
        Self.title(of: period)
    }

    /// "Dicembre 2026" o "2026": il titolo del pulsante del periodo e delle voci del suo menu.
    static func title(of period: StatisticsPeriod) -> String {
        switch period {
        case .month(let month): DayFormat.monthTitle(month)
        case .year(let year): String(year)
        }
    }

    /// I periodi di riferimento: gli ultimi 3 mesi, o l'anno precedente (S2, `docs/CONFRONTO-MEDIA.md`).
    var comparison: PeriodComparison? {
        period.comparison(today: today, firstMovement: firstMovement)
    }

    /// I giorni del valore confrontato: fino a oggi con il periodo in corso. La vista riavvia la lettura quando cambia.
    var comparedRange: DayRange {
        period.range(until: today)
    }

    /// I totali da confrontare: quelli del periodo, o quelli fino a oggi se è in corso; `nil` finché non arrivano.
    private var comparedSource: [CategoryTotal]? {
        if comparedRange == period.range { return totals }
        return comparedTotalsRange == comparedRange ? comparedTotals : nil
    }

    /// I totali di riferimento solo se sono quelli del confronto attuale, non di uno di prima.
    private var currentComparisonTotals: ComparisonTotals? {
        guard let comparisonTotals, comparisonTotals.comparison == comparison else { return nil }
        return comparisonTotals
    }

    /// Le righe del tipo scelto, dalla più alta. Senza investimenti, se esclusi.
    var rows: [CategoryTotal] {
        filtered(totals)
    }

    var total: Int64 {
        rows.reduce(0) { $0 + $1.amount }
    }

    /// La media di riferimento (S2), con lo stesso filtro sugli investimenti del periodo mostrato.
    var averageTotal: Int64? {
        currentComparisonTotals?.average(of: kind, includingInvestments: includesInvestments)
    }

    /// Il totale da confrontare con la media: fino a oggi con il periodo in corso.
    private var comparedTotal: Int64? {
        comparedSource.map { filtered($0).reduce(0) { $0 + $1.amount } }
    }

    /// Variazione del totale sulla media degli ultimi periodi; `nil` se non c'è niente né ora né prima.
    var totalChange: PercentChange? {
        guard let comparedTotal else { return nil }
        return currentComparisonTotals?.change(of: comparedTotal, kind: kind, includingInvestments: includesInvestments)
    }

    /// La stessa variazione in euro, con il segno: sul Mac accanto alla percentuale (M6).
    var totalDifference: Int64? {
        guard let comparedTotal, let averageTotal else { return nil }
        return comparedTotal - averageTotal
    }

    /// La media di una categoria nei periodi di riferimento; `nil` senza confronto.
    func average(of row: CategoryTotal) -> Int64? {
        currentComparisonTotals?.average(of: row)
    }

    /// Il totale di una categoria nel periodo precedente intero: 0 se allora non c'era, `nil` finché non arriva.
    func previousAmount(of row: CategoryTotal) -> Int64? {
        guard let previous = period.previous, previousTotalsPeriod == previous else { return nil }
        return previousTotals.first { $0.id == row.id }?.amount ?? 0
    }

    /// Variazione di una categoria sulla sua media degli ultimi periodi (S3): "nuova" se allora non c'era.
    func change(of row: CategoryTotal) -> PercentChange? {
        guard let comparedSource else { return nil }
        let compared = comparedSource.first { $0.id == row.id }?.amount ?? 0
        return currentComparisonTotals?.change(of: CategoryTotal(category: row.category, kind: row.kind, amount: compared, count: 0))
    }

    /// Dove porta una riga (S3): i movimenti della categoria, o gli acquisti o le vendite di asset, nel periodo.
    func route(for row: CategoryTotal) -> HistoryRoute {
        if let category = row.category {
            return .category(category.id, period)
        }
        return .assetTrades(row.kind == .expense ? .buy : .sell, period)
    }

    /// Quota di `row` sul totale del tipo, tra 0 e 1.
    func share(of row: CategoryTotal) -> Double {
        total > 0 ? Double(row.amount) / Double(total) : 0
    }

    /// Lunghezza della barra di `row`, tra 0 e 1: relativa alla categoria più alta, così si confrontano (S3).
    func barLength(of row: CategoryTotal) -> Double {
        guard let largest = rows.first?.amount, largest > 0 else { return 0 }
        return Double(row.amount) / Double(largest)
    }

    /// Acquisti (tra le uscite) o vendite (tra le entrate) di asset del periodo: l'importo che l'interruttore
    /// aggiunge o toglie. Zero se non ce ne sono, e allora l'interruttore non serve.
    var investmentAmount: Int64 {
        totals.filter { $0.kind == kind && $0.isInvestment }.reduce(0) { $0 + $1.amount }
    }

    private func filtered(_ totals: [CategoryTotal]) -> [CategoryTotal] {
        totals.filter { $0.kind == kind && (includesInvestments || !$0.isInvestment) }
    }

    // MARK: Periodo

    /// Niente periodi futuri: non avrebbero movimenti da mostrare, salvo quelli già registrati in anticipo.
    var canGoToNext: Bool {
        switch granularity {
        case .month: month < currentMonth
        case .year: month.year < currentMonth.year
        }
    }

    var canGoToPrevious: Bool {
        period.previous != nil
    }

    var isCurrentPeriod: Bool {
        switch granularity {
        case .month: month == currentMonth
        case .year: month.year == currentMonth.year
        }
    }

    /// Le voci del menu del periodo (S2): gli ultimi mesi o anni fino a quello in corso, più quello mostrato
    /// se è più vecchio.
    var recentPeriods: [StatisticsPeriod] {
        var periods: [StatisticsPeriod] = []
        var next: StatisticsPeriod? = switch granularity {
        case .month: .month(currentMonth)
        case .year: .year(currentMonth.year)
        }
        let count = granularity == .month ? Self.recentMonthCount : Self.recentYearCount
        while let candidate = next, periods.count < count {
            periods.append(candidate)
            next = candidate.previous
        }
        if !periods.contains(period) {
            periods.append(period)
        }
        return periods
    }

    func goToNext() {
        guard canGoToNext else { return }
        switch granularity {
        case .month:
            if let next = month.next { month = next }
        case .year:
            // Mai oltre il mese corrente, anche arrivando all'anno in corso.
            if let next = YearMonth(year: month.year + 1, month: month.month) { month = min(next, currentMonth) }
        }
    }

    func goToPrevious() {
        switch granularity {
        case .month:
            if let previous = month.previous { month = previous }
        case .year:
            if let previous = YearMonth(year: month.year - 1, month: month.month) { month = previous }
        }
    }

    func goToCurrentPeriod() {
        month = currentMonth
    }

    /// Un mese o un anno scelto dal menu, o chiesto da fuori (per esempio da "Tutte" in Home).
    func show(_ period: StatisticsPeriod) {
        switch period {
        case .month(let month):
            self.month = month
            granularity = .month
        case .year(let year):
            // L'anno in corso parte dal mese corrente, un anno passato da dicembre.
            month = YearMonth(year: year, month: year == currentMonth.year ? currentMonth.month : 12) ?? currentMonth
            granularity = .year
        }
    }

    // MARK: Andamento, mesi e anni (Mac)

    /// Le barre dell'andamento: i 12 mesi fino a quello mostrato, o gennaio-dicembre dell'anno; anche quelli vuoti.
    var trendMonths: [MonthTotals] {
        let months: [YearMonth]
        switch granularity {
        case .month:
            var list: [YearMonth] = []
            var next: YearMonth? = month
            while let current = next, list.count < Self.recentMonthCount {
                list.insert(current, at: 0)
                next = current.previous
            }
            months = list
        case .year:
            months = (1...12).compactMap { YearMonth(year: month.year, month: $0) }
        }
        return months.map(totals(of:))
    }

    /// I mesi dell'anno mostrato fino a quello in corso, da gennaio: la tabella della vista Anno.
    var monthsOfYear: [MonthTotals] {
        (1...12)
            .compactMap { YearMonth(year: month.year, month: $0) }
            .filter { $0 <= currentMonth }
            .map(totals(of:))
    }

    private func totals(of month: YearMonth) -> MonthTotals {
        monthlyTotals.first { $0.month == month } ?? MonthTotals(month: month, totals: PeriodTotals())
    }

    // MARK: Letture

    func observeTotals() async {
        do {
            for try await value in repositories.operations.observeCategoryTotals(for: period) {
                totals = value
                hasLoaded = true
            }
        } catch {
            loadFailed = true
        }
    }

    /// I totali fino a oggi, solo con il periodo in corso. La vista la riavvia quando cambia `comparedRange`.
    func observeComparedTotals() async {
        guard comparedRange != period.range else {
            comparedTotals = []
            comparedTotalsRange = nil
            return
        }
        let range = comparedRange
        do {
            for try await value in repositories.operations.observeCategoryTotals(in: [range]) {
                comparedTotals = value
                comparedTotalsRange = range
            }
        } catch {
            loadFailed = true
        }
    }

    /// La vista la riavvia quando cambia `comparison`.
    func observeComparisonTotals() async {
        guard let comparison else {
            comparisonTotals = nil
            return
        }
        do {
            for try await value in repositories.operations.observeCategoryTotals(in: comparison.ranges) {
                comparisonTotals = ComparisonTotals(comparison: comparison, sums: value)
            }
        } catch {
            loadFailed = true
        }
    }

    /// I totali del periodo precedente, solo sul Mac. La vista la riavvia quando cambia il periodo.
    func observePreviousTotals() async {
        guard let previous = period.previous else {
            previousTotals = []
            previousTotalsPeriod = nil
            return
        }
        do {
            for try await value in repositories.operations.observeCategoryTotals(for: previous) {
                previousTotals = value
                previousTotalsPeriod = previous
            }
        } catch {
            loadFailed = true
        }
    }

    /// Con o senza acquisti e vendite di asset, come "Includi investimenti": la vista la riavvia quando cambia.
    func observeMonthlyTotals() async {
        do {
            for try await value in repositories.operations.observeMonthlyTotals(
                year: nil, includingInvestments: includesInvestments
            ) {
                monthlyTotals = value
            }
        } catch {
            loadFailed = true
        }
    }

    /// Come `observeMonthlyTotals()`.
    func observeYearlyTotals() async {
        do {
            for try await value in repositories.operations.observeYearlyTotals(includingInvestments: includesInvestments) {
                yearlyTotals = value
            }
        } catch {
            loadFailed = true
        }
    }

    func observeFirstMovement() async {
        do {
            for try await value in repositories.movements.observeFirstMovementDay() {
                firstMovement = value
            }
        } catch {
            loadFailed = true
        }
    }

    func observeCurrency() async {
        do {
            for try await value in repositories.accounts.observeAccounts(includingArchived: true) {
                currency = value.first?.currency
            }
        } catch {
            loadFailed = true
        }
    }
}

