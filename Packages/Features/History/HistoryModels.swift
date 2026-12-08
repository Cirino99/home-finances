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

    let period: StatisticsPeriod?
    /// Aperta da una riga delle Statistiche: la categoria è il soggetto della vista, non un filtro in più.
    let isCategoryView: Bool

    /// Il mese di "Operazioni del mese", con il suo riepilogo.
    var month: YearMonth? {
        if case .month(let month) = period { month } else { nil }
    }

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
    /// Le letture fuori dal pager: totali, categorie, conti.
    private var otherLoadFailed = false
    /// Il testo dell'avviso dopo un'eliminazione non riuscita (PIANO-GRAFICA § 2.5).
    private(set) var deleteError: String?

    private let repositories: HistoryRepositories

    convenience init(
        month: YearMonth?,
        repositories: HistoryRepositories,
        pageSize: Int = MovementQuery.defaultPageSize,
        searchDelay: Duration = .milliseconds(300)
    ) {
        self.init(period: month.map(StatisticsPeriod.month), category: nil, repositories: repositories, pageSize: pageSize, searchDelay: searchDelay)
    }

    init(
        period: StatisticsPeriod?,
        category: CategoryID?,
        repositories: HistoryRepositories,
        pageSize: Int = MovementQuery.defaultPageSize,
        searchDelay: Duration = .milliseconds(300)
    ) {
        self.period = period
        isCategoryView = category != nil
        categoryID = category
        self.repositories = repositories
        pager = MovementPager(
            filter: MovementQuery(period: period, searchText: "", categoryID: category),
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
            accountID: accountID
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
        kind != nil || categoryID != nil || accountID != nil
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
