import Core
import Foundation
import Observation

/// Stato della Home (§ 8.2). Le letture restano attive finché la vista è presente:
/// dopo ogni inserimento, modifica o eliminazione la schermata si aggiorna da sola.
@MainActor
@Observable
public final class HomeModel {
    /// Le ultime operazioni sono le più recenti in assoluto, non quelle del mese selezionato,
    /// trasferimenti compresi.
    public static let recentLimit = 2
    /// Mesi proposti nel menu del mese.
    public static let recentMonthCount = 12

    public private(set) var today: Day
    public private(set) var month: YearMonth
    public private(set) var totals = PeriodTotals()
    /// Spese per categoria del mese, fino a oggi se è in corso (MIGLIORIE-GRAFICHE G2, `docs/HOME-CATEGORIE.md`).
    public private(set) var categoryTotals: [CategoryTotal] = []
    public private(set) var hasLoadedCategories = false
    /// Totali per categoria sommati sui mesi di riferimento, da cui medie e variazioni.
    public private(set) var comparisonTotals: ComparisonTotals?
    /// Il primo movimento registrato: da lì parte lo storico della media.
    public private(set) var firstMovement: Day?
    /// "Includi investimenti" delle Statistiche (S4): vale per il confronto nel riepilogo, non per le righe.
    public var includesInvestments = false
    /// Operazioni e trasferimenti (§ 8.2).
    public private(set) var recent: [MovementListItem] = []
    public private(set) var currency: String?
    public private(set) var hasLoadedRecent = false
    public private(set) var loadFailed = false

    private let operations: any OperationRepository
    private let movements: any MovementRepository
    private let accounts: any AccountRepository
    private let now: () -> Date
    private let calendar: Calendar

    public init(
        operations: any OperationRepository,
        movements: any MovementRepository,
        accounts: any AccountRepository,
        now: @escaping () -> Date = { Date() },
        calendar: Calendar = .current
    ) {
        self.operations = operations
        self.movements = movements
        self.accounts = accounts
        self.now = now
        self.calendar = calendar
        let today = Day(containing: now(), calendar: calendar)
        self.today = today
        month = today.yearMonth
    }

    // MARK: Selettore del mese

    public var currentMonth: YearMonth {
        today.yearMonth
    }

    public var isCurrentMonth: Bool {
        month == currentMonth
    }

    /// Niente mesi futuri (§ 8.2).
    public var canGoToNextMonth: Bool {
        month < currentMonth
    }

    public var canGoToPreviousMonth: Bool {
        month.previous != nil
    }

    public func goToPreviousMonth() {
        if let previous = month.previous {
            month = previous
        }
    }

    public func goToNextMonth() {
        if canGoToNextMonth, let next = month.next {
            month = next
        }
    }

    public func goToCurrentMonth() {
        month = currentMonth
    }

    /// Un mese scelto dal menu: mai uno futuro.
    public func select(_ month: YearMonth) {
        self.month = min(month, currentMonth)
    }

    /// Le voci del menu del mese: gli ultimi mesi fino al corrente, più quello mostrato se è più vecchio.
    public var recentMonths: [YearMonth] {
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

    // MARK: Spese del mese (G2)

    /// I giorni delle spese per categoria: il mese intero, o fino a oggi se è in corso. La vista riavvia la
    /// lettura quando cambia.
    public var categoryRange: DayRange {
        StatisticsPeriod.month(month).range(until: today)
    }

    /// I mesi di riferimento: i 3 completi prima di quello mostrato, dal primo movimento (`docs/CONFRONTO-MEDIA.md`).
    public var comparison: PeriodComparison? {
        StatisticsPeriod.month(month).comparison(today: today, firstMovement: firstMovement)
    }

    /// I totali di riferimento solo se sono quelli del confronto attuale, non di un altro mese.
    private var currentComparisonTotals: ComparisonTotals? {
        guard let comparisonTotals, comparisonTotals.comparison == comparison else { return nil }
        return comparisonTotals
    }

    /// Le spese per categoria, dalla più alta e a parità di importo per nome. Mai gli acquisti di asset,
    /// come nelle Statistiche con "Includi investimenti" spento (S4).
    public var expenseCategories: [CategoryTotal] {
        Self.expenses(in: categoryTotals).sorted { lhs, rhs in
            lhs.amount != rhs.amount ? lhs.amount > rhs.amount : lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    public var spending: Int64 {
        expenseCategories.reduce(0) { $0 + $1.amount }
    }

    /// La categoria più alta del mese: le barre sono relative a lei, non al totale.
    public var largestCategoryAmount: Int64 {
        expenseCategories.first?.amount ?? 0
    }

    /// Le spese del confronto: con gli acquisti di asset se "Includi investimenti" è acceso.
    private var comparedSpending: Int64 {
        categoryTotals
            .filter { $0.kind == .expense && (includesInvestments || !$0.isInvestment) }
            .reduce(0) { $0 + $1.amount }
    }

    /// La media delle spese di riferimento, con lo stesso criterio sugli investimenti.
    public var averageSpending: Int64? {
        currentComparisonTotals?.average(of: .expense, includingInvestments: includesInvestments)
    }

    /// Variazione delle spese sulla media: la riga sotto il saldo. `nil` senza storico.
    public var spendingChange: PercentChange? {
        currentComparisonTotals?.change(of: comparedSpending, kind: .expense, includingInvestments: includesInvestments)
    }

    /// Variazione di una categoria sulla sua media, solo a mese concluso: con il mese in corso il confronto
    /// resta nel riepilogo (regole delle categorie in Home).
    public func change(of row: CategoryTotal) -> PercentChange? {
        guard let totals = currentComparisonTotals, !totals.comparison.isPartial else { return nil }
        return totals.change(of: row)
    }

    /// Le righe di "Spese per categoria" con al massimo `limit` righe: se le categorie sono di più, le prime
    /// `limit - 1` e "Altre N categorie" in fondo, con N sempre almeno 2.
    public func categoryRows(limit: Int) -> CategoryRows {
        let all = expenseCategories
        guard all.count > limit, limit > 1 else { return CategoryRows(shown: all, others: nil) }
        let shown = Array(all.prefix(limit - 1))
        let others = all.dropFirst(shown.count)
        return CategoryRows(shown: shown, others: CategoryRows.Others(count: others.count, amount: others.reduce(0) { $0 + $1.amount }))
    }

    private static func expenses(in totals: [CategoryTotal]) -> [CategoryTotal] {
        totals.filter { $0.kind == .expense && !$0.isInvestment }
    }

    /// Da chiamare al ritorno in primo piano: la data può essere cambiata. Chi stava
    /// guardando il mese corrente resta sul mese corrente.
    public func refreshToday() {
        let wasCurrentMonth = isCurrentMonth
        today = Day(containing: now(), calendar: calendar)
        if wasCurrentMonth {
            month = currentMonth
        }
    }

    // MARK: Letture

    /// Totali del mese selezionato. La vista la riavvia quando cambia `month`.
    public func observeTotals() async {
        do {
            for try await value in operations.observeTotals(for: month) {
                totals = value
            }
        } catch {
            loadFailed = true
        }
    }

    /// Spese per categoria in `categoryRange`. La vista la riavvia quando cambia.
    public func observeCategoryTotals() async {
        do {
            for try await value in operations.observeCategoryTotals(in: [categoryRange]) {
                categoryTotals = value
                hasLoadedCategories = true
            }
        } catch {
            loadFailed = true
        }
    }

    /// Le stesse, sommate sui mesi di riferimento. La vista la riavvia quando cambia `comparison`.
    public func observeComparisonTotals() async {
        guard let comparison else {
            comparisonTotals = nil
            return
        }
        do {
            for try await value in operations.observeCategoryTotals(in: comparison.ranges) {
                comparisonTotals = ComparisonTotals(comparison: comparison, sums: value)
            }
        } catch {
            loadFailed = true
        }
    }

    public func observeFirstMovement() async {
        do {
            for try await value in movements.observeFirstMovementDay() {
                firstMovement = value
            }
        } catch {
            loadFailed = true
        }
    }

    public func observeRecent() async {
        do {
            for try await value in movements.observeRecentMovements(limit: Self.recentLimit) {
                recent = value
                hasLoadedRecent = true
            }
        } catch {
            loadFailed = true
        }
    }

    /// Valuta dell'app, unica in v1 (§ 6.1): quella del primo conto.
    public func observeCurrency() async {
        do {
            for try await value in accounts.observeAccounts(includingArchived: true) {
                currency = value.first?.currency
            }
        } catch {
            loadFailed = true
        }
    }
}

/// Le righe di "Spese per categoria" in Home (G2).
public struct CategoryRows: Equatable, Sendable {
    /// "Altre N categorie": quante e la loro somma.
    public struct Others: Equatable, Sendable {
        public let count: Int
        public let amount: Int64
    }

    public let shown: [CategoryTotal]
    public let others: Others?
}
