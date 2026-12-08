import Core
import DesignSystem
import Foundation
import Observation
import SwiftUI

/// I movimenti del Mac in tabella (MIGLIORIE-GRAFICHE M2): un mese alla volta, con i filtri per tipo e la ricerca.
/// Scrivendo, la ricerca guarda tutti i periodi, o solo il mese aperto se si sceglie l'ambito "Solo <mese>";
/// cancellandola si torna al mese. Le righe arrivano a pagine, come nello Storico.
@MainActor
@Observable
final class MovementTableModel {
    /// I filtri a pillola sopra la tabella.
    enum Filter: Hashable, CaseIterable {
        case all
        case income
        case expense
        case transfers

        var kind: MovementKind? {
            switch self {
            case .all: nil
            case .income: .income
            case .expense: .expense
            case .transfers: .transfer
            }
        }
    }

    /// Dove cerca il testo scritto.
    enum SearchScope: Hashable {
        case allPeriods
        case month
    }

    /// Righe per pagina: un mese di solito ci sta tutto.
    static let pageSize = 200
    /// Mesi proposti nel menu del mese.
    static let recentMonthCount = 12

    private(set) var month: YearMonth
    var filter: Filter = .all {
        didSet {
            updateFilter()
            // Una categoria dell'altro tipo, o una qualsiasi con i trasferimenti, escluderebbe tutto.
            if let categoryID, !visibleCategories.contains(where: { $0.id == categoryID }) {
                self.categoryID = nil
            }
        }
    }
    /// Le pillole Categoria e Conto (MIGLIORIE-GRAFICHE G4); il periodo resta quello della toolbar.
    var categoryID: CategoryID? {
        didSet { updateFilter() }
    }
    var accountID: AccountID? {
        didSet { updateFilter() }
    }
    private(set) var categories: [OperationCategory] = []
    private(set) var accounts: [Account] = []
    var searchText = "" {
        didSet { updateFilter() }
    }
    var scope: SearchScope = .allPeriods {
        didSet { updateFilter() }
    }
    private(set) var monthTotals = PeriodTotals()
    /// I totali dei risultati della ricerca, di tutte le pagine; `nil` senza ricerca o finché non arrivano.
    private(set) var searchTotals: MovementTotals?
    private(set) var otherLoadFailed = false
    /// La valuta dell'app, unica in v1 (§ 6.1): quella del primo conto.
    private(set) var currency: String?

    let today: Day
    private let pager: MovementPager
    private let repositories: HistoryRepositories
    private let searchDelay: Duration

    init(
        repositories: HistoryRepositories,
        now: Date = Date(),
        calendar: Calendar = .current,
        pageSize: Int = MovementTableModel.pageSize,
        searchDelay: Duration = .milliseconds(300)
    ) {
        let today = Day(containing: now, calendar: calendar)
        self.today = today
        month = today.yearMonth
        self.repositories = repositories
        self.searchDelay = searchDelay
        pager = MovementPager(
            filter: MovementQuery(period: .month(today.yearMonth), searchText: ""),
            movements: repositories.movements,
            pageSize: pageSize,
            searchDelay: searchDelay
        )
    }

    // MARK: Filtri e ricerca

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Con la ricerca su tutti i periodi la tabella mostra la data completa e i totali dei risultati.
    var showsAllPeriods: Bool {
        isSearching && scope == .allPeriods
    }

    private var period: StatisticsPeriod? {
        showsAllPeriods ? nil : .month(month)
    }

    private func updateFilter() {
        pager.filter = MovementQuery(
            period: period, searchText: searchText, kind: filter.kind, categoryID: categoryID, accountID: accountID
        )
    }

    /// Le categorie del tipo scelto; nessuna con i trasferimenti, che non ne hanno.
    var visibleCategories: [OperationCategory] {
        switch filter {
        case .transfers: []
        case .all: categories
        case .income: categories.filter { $0.kind == .income }
        case .expense: categories.filter { $0.kind == .expense }
        }
    }

    /// Il filtro per conto serve solo con più conti, o se è già attivo.
    var showsAccountFilter: Bool {
        accounts.count > 1 || accountID != nil
    }

    /// La vista riavvia la lettura quando cambia: mese, filtro, ricerca o pagine.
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

    var hasMore: Bool {
        pager.hasMore
    }

    func loadMore() {
        pager.loadMore()
    }

    // MARK: Mese

    var currentMonth: YearMonth {
        today.yearMonth
    }

    var isCurrentMonth: Bool {
        month == currentMonth
    }

    /// Niente mesi futuri, come in Home.
    var canGoToNextMonth: Bool {
        month < currentMonth
    }

    var canGoToPreviousMonth: Bool {
        month.previous != nil
    }

    func goToPreviousMonth() {
        if let previous = month.previous { select(previous) }
    }

    func goToNextMonth() {
        if canGoToNextMonth, let next = month.next { select(next) }
    }

    func goToCurrentMonth() {
        select(currentMonth)
    }

    func select(_ month: YearMonth) {
        self.month = min(month, currentMonth)
        updateFilter()
    }

    /// Le voci del menu del mese: gli ultimi mesi fino al corrente, più quello mostrato se è più vecchio.
    var recentMonths: [YearMonth] {
        var months: [YearMonth] = []
        var next: YearMonth? = currentMonth
        while let candidate = next, months.count < Self.recentMonthCount {
            months.append(candidate)
            next = candidate.previous
        }
        if !months.contains(month) {
            months.append(month)
        }
        return months
    }

    // MARK: Letture

    func observeItems() async {
        await pager.observe()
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

    /// I conti, per la pillola Conto, e la valuta dell'app.
    func observeCurrency() async {
        do {
            for try await value in repositories.accounts.observeAccounts(includingArchived: true) {
                currency = value.first?.currency
                accounts = value
            }
        } catch {
            otherLoadFailed = true
        }
    }

    /// Entrate, uscite e saldo del mese, come in Home (§ 6.4). La vista la riavvia quando cambia il mese.
    func observeMonthTotals() async {
        do {
            for try await value in repositories.operations.observeTotals(for: month) {
                monthTotals = value
            }
        } catch {
            otherLoadFailed = true
        }
    }

    /// I totali di tutti i risultati, non solo delle pagine lette. La vista la riavvia quando cambia `query`;
    /// come la ricerca, aspetta che si smetta di scrivere.
    func observeSearchTotals() async {
        guard isSearching else {
            searchTotals = nil
            return
        }
        do {
            try await Task.sleep(for: searchDelay)
        } catch {
            return
        }
        var all = pager.filter
        all.limit = .max
        do {
            for try await value in repositories.movements.observeMovements(all) {
                searchTotals = MovementTotals(value)
            }
        } catch {
            otherLoadFailed = true
        }
    }
}

