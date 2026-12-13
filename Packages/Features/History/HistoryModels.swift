import Core
import Foundation
import Observation

/// Repository usati dallo Storico.
struct HistoryRepositories {
    let operations: any OperationRepository
    let transfers: any TransferRepository
    let movements: any MovementRepository
    let categories: any CategoryRepository
    let accounts: any AccountRepository
    let assets: any AssetRepository

    var deleter: MovementDeleter {
        MovementDeleter(operations: operations, transfers: transfers, assets: assets)
    }
}

/// Operazioni e trasferimenti raggruppati per giorno, con ricerca, filtri e pagine (§ 8.3).
/// Con `period` è la vista "Operazioni del mese", o i movimenti di una categoria in un mese o in un anno (S3).
@MainActor
@Observable
final class OperationListModel {
    struct DaySection: Identifiable, Equatable {
        let day: Day
        let items: [MovementListItem]

        var id: Day { day }
    }

    /// Il mese o l'anno mostrato: il filtro Periodo (MIGLIORIE-GRAFICHE G4), fisso in "Operazioni del mese".
    var period: StatisticsPeriod? {
        didSet { updateFilter() }
    }
    /// Aperta da una riga delle Statistiche: la categoria, o gli acquisti o le vendite di asset, sono il soggetto della
    /// vista, non un filtro in più.
    let isCategoryView: Bool
    /// Gli acquisti o le vendite di asset, da "Acquisti di asset" o "Vendite di asset" nelle Statistiche: senza i
    /// filtri Tipo e Categoria, che li escluderebbero.
    let assetTradeKind: AssetTradeKind?

    /// Tipo e Categoria non servono quando la vista mostra solo acquisti o vendite di asset.
    var showsKindAndCategoryFilters: Bool {
        assetTradeKind == nil
    }
    /// "Operazioni del mese", aperta da un mese: il periodo è quello della vista, con il suo riepilogo.
    let isMonthView: Bool

    /// Il mese di "Operazioni del mese", con il suo riepilogo.
    var month: YearMonth? {
        guard isMonthView, case .month(let month) = period else { return nil }
        return month
    }

    /// La pillola Periodo, dove il periodo non lo decide la vista.
    var showsPeriodFilter: Bool {
        !isMonthView
    }

    /// Mesi proposti come scorciatoie nel menu del periodo, dal corrente.
    static let periodShortcutCount = 4

    var searchText = "" {
        didSet { updateFilter() }
    }
    var kind: MovementKind? {
        didSet {
            updateFilter()
            // Una categoria dell'altro tipo, o una qualsiasi con i trasferimenti, escluderebbe tutto.
            if let categoryID, !visibleCategories.contains(where: { $0.id == categoryID }) {
                self.categoryID = nil
            }
        }
    }
    var categoryID: CategoryID? {
        didSet { updateFilter() }
    }
    var accountID: AccountID? {
        didSet { updateFilter() }
    }

    /// Pagine e ricerca, in comune con i movimenti di un conto (MIGLIORIE-GRAFICHE C1).
    private let pager: MovementPager
    private(set) var totals = PeriodTotals()
    private(set) var categories: [OperationCategory] = []
    private(set) var accounts: [Account] = []
    /// Entrate − uscite di ogni giorno con i filtri attivi, di tutte le pagine (G4).
    private(set) var dayTotals: [Day: Int64] = [:]
    /// I mesi con movimenti, dal più recente: le scelte di "Scegli mese…" e "Scegli anno…".
    private(set) var movementMonths: [YearMonth] = []
    /// Le letture fuori dal pager: totali, categorie, conti.
    private var otherLoadFailed = false
    /// Il testo dell'avviso dopo un'eliminazione non riuscita (PIANO-GRAFICA § 2.5).
    private(set) var deleteError: String?

    private let repositories: HistoryRepositories
    private let searchDelay: Duration
    private let currentMonth: YearMonth

    convenience init(
        month: YearMonth?,
        repositories: HistoryRepositories,
        pageSize: Int = MovementQuery.defaultPageSize,
        searchDelay: Duration = .milliseconds(300)
    ) {
        self.init(
            period: month.map(StatisticsPeriod.month), category: nil, repositories: repositories,
            pageSize: pageSize, searchDelay: searchDelay
        )
    }

    init(
        period: StatisticsPeriod?,
        category: CategoryID?,
        assetTradeKind: AssetTradeKind? = nil,
        repositories: HistoryRepositories,
        pageSize: Int = MovementQuery.defaultPageSize,
        searchDelay: Duration = .milliseconds(300),
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.period = period
        isCategoryView = category != nil || assetTradeKind != nil
        self.assetTradeKind = assetTradeKind
        isMonthView = category == nil && assetTradeKind == nil && period != nil
        categoryID = category
        self.repositories = repositories
        self.searchDelay = searchDelay
        currentMonth = YearMonth(containing: now, calendar: calendar)
        pager = MovementPager(
            filter: MovementQuery(period: period, searchText: "", categoryID: category, assetTradeKind: assetTradeKind),
            movements: repositories.movements,
            pageSize: pageSize,
            searchDelay: searchDelay
        )
    }

    /// I filtri e la ricerca passano al pager, che riparte dalla prima pagina quando cambiano.
    private func updateFilter() {
        pager.filter = MovementQuery(
            period: period,
            searchText: searchText,
            kind: kind,
            categoryID: categoryID,
            accountID: accountID,
            assetTradeKind: assetTradeKind
        )
    }

    /// La vista riavvia la lettura quando cambia: ricerca, filtri o numero di pagine.
    var query: MovementQuery {
        pager.query
    }

    var items: [MovementListItem] {
        pager.items
    }

    var hasLoaded: Bool {
        pager.hasLoaded
    }

    var loadFailed: Bool {
        pager.loadFailed || otherLoadFailed
    }

    var sections: [DaySection] {
        items.sections(by: \.date).map { DaySection(day: $0.key, items: $0.items) }
    }

    /// Una pagina piena può averne un'altra dopo; una incompleta è l'ultima.
    var hasMore: Bool {
        pager.hasMore
    }

    var isFiltering: Bool {
        kind != nil || categoryID != nil || accountID != nil || (showsPeriodFilter && period != nil)
    }

    /// Quanti filtri sono attivi: il badge sul pulsante Filtri (G4). Il periodo conta solo dove si sceglie.
    var activeFilterCount: Int {
        [kind != nil, categoryID != nil, accountID != nil, showsPeriodFilter && period != nil].count(where: \.self)
    }

    /// I filtri senza pagine: la lettura dei totali per giorno riparte quando cambiano.
    var filter: MovementQuery {
        pager.filter
    }

    /// Con i soli trasferimenti e nessun conto non c'è un totale: visti da fuori non cambiano nulla.
    var showsDayTotals: Bool {
        !(kind == .transfer && accountID == nil)
    }

    /// Il totale di un giorno per l'intestazione; `nil` se non si mostra o non è ancora arrivato.
    func dayTotal(_ day: Day) -> Int64? {
        showsDayTotals ? dayTotals[day] : nil
    }

    /// Le scorciatoie del menu del periodo: gli ultimi mesi fino al corrente.
    var periodShortcuts: [YearMonth] {
        var months: [YearMonth] = []
        var next: YearMonth? = currentMonth
        while let month = next, months.count < Self.periodShortcutCount {
            months.append(month)
            next = month.previous
        }
        return months
    }

    /// Gli anni con movimenti, dal più recente.
    var movementYears: [Int] {
        Array(Set(movementMonths.map(\.year))).sorted(by: >)
    }

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Categorie del tipo scelto. Nessuna con trasferimenti e investimenti, che non ne hanno.
    var visibleCategories: [OperationCategory] {
        guard kind != .transfer, kind != .investment else { return [] }
        return categories.filter { kind == nil || $0.kind == kind?.operationKind }
    }

    /// Il conto del filtro, mostrato nell'etichetta sopra l'elenco (§ 8.3).
    var filteredAccount: Account? {
        accounts.first { $0.id == accountID }
    }

    /// Il filtro per conto serve solo con più conti, o se è già attivo (per esempio su un conto archiviato).
    var showsAccountFilter: Bool {
        accounts.count > 1 || accountID != nil
    }

    var currency: String? {
        accounts.first?.currency
    }

    func loadMore() {
        pager.loadMore()
    }

    func clearFilters() {
        kind = nil
        categoryID = nil
        accountID = nil
        if showsPeriodFilter { period = nil }
    }

    var deleteFailed: Bool {
        deleteError != nil
    }

    func delete(_ id: MovementID) async {
        do {
            try await repositories.deleter.delete(id)
        } catch {
            deleteError = MovementDeleter.failureMessage(for: error, of: id)
        }
    }

    func clearDeleteFailure() {
        deleteError = nil
    }

    // MARK: Letture

    func observeItems() async {
        await pager.observe()
    }

    /// La vista la riavvia quando cambia `filter`; come la ricerca, aspetta che si smetta di scrivere.
    func observeDayTotals() async {
        if isSearching {
            do {
                try await Task.sleep(for: searchDelay)
            } catch {
                return
            }
        }
        do {
            for try await value in repositories.movements.observeDayTotals(filter) {
                dayTotals = value
            }
        } catch {
            otherLoadFailed = true
        }
    }

    func observeMovementMonths() async {
        do {
            for try await value in repositories.movements.observeMovementMonths() {
                movementMonths = value
            }
        } catch {
            otherLoadFailed = true
        }
    }

    /// Riepilogo in testa a "Operazioni del mese": entrate e uscite, senza i trasferimenti (§ 6.4).
    func observeTotals() async {
        guard let month else { return }
        do {
            for try await value in repositories.operations.observeTotals(for: month) {
                totals = value
            }
        } catch {
            otherLoadFailed = true
        }
    }

    func observeCategories() async {
        do {
            for try await value in repositories.categories.observeCategories(includingArchived: true) {
                categories = value
            }
        } catch {
            otherLoadFailed = true
        }
    }

    func observeAccounts() async {
        do {
            for try await value in repositories.accounts.observeAccounts(includingArchived: true) {
                accounts = value
            }
        } catch {
            otherLoadFailed = true
        }
    }
}

/// Mesi con almeno un'operazione, tutti o di un solo anno (§ 8.3).
@MainActor
@Observable
final class MonthsModel {
    let year: Int?
    private(set) var rows: [MonthTotals] = []
    private(set) var currency: String?
    private(set) var hasLoaded = false
    private(set) var loadFailed = false

    private let repositories: HistoryRepositories
    private let currentMonth: YearMonth

    init(year: Int?, repositories: HistoryRepositories, now: Date = Date(), calendar: Calendar = .current) {
        self.year = year
        self.repositories = repositories
        currentMonth = YearMonth(containing: now, calendar: calendar)
    }

    /// Dodici mesi consecutivi, dal più vecchio, compresi quelli senza operazioni:
    /// gli ultimi 12, oppure gennaio-dicembre se è indicato un anno.
    var chartMonths: [MonthTotals] {
        var months: [YearMonth] = []
        if let year {
            months = (1...12).compactMap { YearMonth(year: year, month: $0) }
        } else {
            var month: YearMonth? = currentMonth
            while let current = month, months.count < 12 {
                months.insert(current, at: 0)
                month = current.previous
            }
        }
        return months.map { month in
            rows.first { $0.month == month } ?? MonthTotals(month: month, totals: PeriodTotals())
        }
    }

    func observeRows() async {
        do {
            for try await value in repositories.operations.observeMonthlyTotals(year: year) {
                rows = value
                hasLoaded = true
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

/// Anni con almeno un'operazione (§ 8.3).
@MainActor
@Observable
final class YearsModel {
    private(set) var rows: [YearTotals] = []
    private(set) var currency: String?
    private(set) var hasLoaded = false
    private(set) var loadFailed = false

    private let repositories: HistoryRepositories

    init(repositories: HistoryRepositories) {
        self.repositories = repositories
    }

    /// Dal più vecchio, per leggere il grafico da sinistra a destra.
    var chartYears: [YearTotals] {
        rows.reversed()
    }

    func observeRows() async {
        do {
            for try await value in repositories.operations.observeYearlyTotals() {
                rows = value
                hasLoaded = true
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
