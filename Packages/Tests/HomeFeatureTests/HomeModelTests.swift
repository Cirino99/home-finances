import Core
import Foundation
import Persistence
import Synchronization
import Testing
@testable import HomeFeature

@MainActor
struct HomeModelTests {
    let database: AppDatabase
    let calendar: Calendar
    let clock = TestClock()
    let account: Account
    let expense: OperationCategory
    let income: OperationCategory

    init() async throws {
        database = try AppDatabase.inMemory()
        try await database.seedIfNeeded(currency: "EUR")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        self.calendar = calendar
        clock.date = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 30, hour: 12)))

        account = try #require(try await Self.first(database.accounts.observeAccounts(includingArchived: false)).first)
        let categories = try await Self.first(database.categories.observeCategories(includingArchived: false))
        expense = try #require(categories.first { $0.kind == .expense })
        income = try #require(categories.first { $0.kind == .income })
    }

    static func first<Value: Sendable>(_ stream: AsyncThrowingStream<Value, any Error>) async throws -> Value {
        for try await value in stream {
            return value
        }
        throw CancellationError()
    }

    func makeModel() -> HomeModel {
        HomeModel(
            operations: database.operations,
            movements: database.movements,
            accounts: database.accounts,
            now: { [clock] in clock.date },
            calendar: calendar
        )
    }

    func add(_ kind: OperationKind, amount: Int64, on date: String) async throws {
        try await database.operations.create(OperationDraft(
            kind: kind,
            amount: amount,
            date: try #require(Day(string: date)),
            accountID: account.id,
            categoryID: kind == .expense ? expense.id : income.id
        ))
    }

    /// Le letture sono asincrone: si attende che il modello arrivi al valore previsto.
    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Condizione non raggiunta in tempo")
    }

    // MARK: Selettore del mese

    @Test func startsOnCurrentMonth() {
        let model = makeModel()
        #expect(model.month == YearMonth(year: 2026, month: 10))
        #expect(model.isCurrentMonth)
        #expect(!model.canGoToNextMonth)
    }

    @Test func cannotGoPastCurrentMonth() {
        let model = makeModel()
        model.goToNextMonth()
        #expect(model.month == YearMonth(year: 2026, month: 10))
    }

    @Test func navigatesAcrossYearsAndBack() {
        let model = makeModel()
        for _ in 0..<10 {
            model.goToPreviousMonth()
        }
        #expect(model.month == YearMonth(year: 2025, month: 12))
        #expect(model.canGoToNextMonth)
        #expect(!model.isCurrentMonth)

        model.goToNextMonth()
        #expect(model.month == YearMonth(year: 2026, month: 1))

        model.goToCurrentMonth()
        #expect(model.isCurrentMonth)
    }

    @Test func newMonthFollowsWhoWasOnCurrentMonth() throws {
        let model = makeModel()
        clock.date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 9)))
        model.refreshToday()
        #expect(model.today == Day(year: 2026, month: 11, day: 1))
        #expect(model.month == YearMonth(year: 2026, month: 11))
    }

    @Test func newMonthKeepsWhoWasOnAPastMonth() throws {
        let model = makeModel()
        model.goToPreviousMonth()
        clock.date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 9)))
        model.refreshToday()
        #expect(model.month == YearMonth(year: 2026, month: 9))
        #expect(model.canGoToNextMonth)
    }

    // MARK: Letture

    @Test func totalsFollowSelectedMonthAndUpdates() async throws {
        try await add(.income, amount: 1000, on: "2026-10-01")
        try await add(.expense, amount: 300, on: "2026-10-30")
        try await add(.expense, amount: 50, on: "2026-09-15")

        let model = makeModel()
        var task = Task { await model.observeTotals() }
        try await waitUntil { model.totals == PeriodTotals(income: 1000, expense: 300) }
        #expect(model.totals.balance == 700)

        // Nuova operazione mentre la Home è visibile.
        try await add(.expense, amount: 200, on: "2026-10-30")
        try await waitUntil { model.totals == PeriodTotals(income: 1000, expense: 500) }

        // Come `.task(id:)`: al cambio di mese la lettura si riavvia.
        task.cancel()
        model.goToPreviousMonth()
        task = Task { await model.observeTotals() }
        try await waitUntil { model.totals == PeriodTotals(income: 0, expense: 50) }
        task.cancel()
    }

    @Test func recentAreAbsoluteAndLimitedToTwo() async throws {
        try await add(.expense, amount: 1, on: "2026-07-01")
        try await add(.expense, amount: 2, on: "2026-08-01")
        try await add(.expense, amount: 3, on: "2026-09-01")
        try await add(.expense, amount: 4, on: "2026-10-01")

        let model = makeModel()
        let task = Task { await model.observeRecent() }
        defer { task.cancel() }
        try await waitUntil { model.hasLoadedRecent }
        #expect(model.recent.map { $0.signedAmount(for: nil) } == [-4, -3])

        // Cambiare mese non cambia le ultime operazioni.
        model.goToPreviousMonth()
        model.goToPreviousMonth()
        #expect(model.recent.map { $0.signedAmount(for: nil) } == [-4, -3])
    }

    /// Le ultime operazioni mostrano anche i trasferimenti, che però non toccano il riepilogo del mese (§ 8.2).
    @Test func recentIncludeTransfersButTotalsDoNot() async throws {
        let savings = try await database.accounts.create(name: "Risparmi", currency: "EUR", initialBalance: 0)
        try await add(.expense, amount: 300, on: "2026-10-01")
        let transfer = try await database.transfers.create(TransferDraft(
            amount: 5000,
            date: try #require(Day(string: "2026-10-02")),
            fromAccountID: account.id,
            toAccountID: savings.id
        ))

        let model = makeModel()
        let recentTask = Task { await model.observeRecent() }
        let totalsTask = Task { await model.observeTotals() }
        defer {
            recentTask.cancel()
            totalsTask.cancel()
        }
        try await waitUntil { model.recent.count == 2 }
        #expect(model.recent.first?.id == .transfer(transfer.id))
        #expect(model.recent.first?.signedAmount(for: nil) == nil, "Senza conto di riferimento non ha segno")

        try await waitUntil { model.totals == PeriodTotals(income: 0, expense: 300) }
    }

    @Test func emptyDatabaseLoadsNoRecent() async throws {
        let model = makeModel()
        #expect(!model.hasLoadedRecent)
        let task = Task { await model.observeRecent() }
        defer { task.cancel() }
        try await waitUntil { model.hasLoadedRecent }
        #expect(model.recent.isEmpty)
    }

    @Test func readsCurrency() async throws {
        let model = makeModel()
        let task = Task { await model.observeCurrency() }
        defer { task.cancel() }
        try await waitUntil { model.currency != nil }
        #expect(model.currency == "EUR")
    }
}

/// Orologio controllato dai test.
final class TestClock: Sendable {
    private let current = Mutex(Date(timeIntervalSince1970: 0))

    var date: Date {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }
}

/// "Spese per categoria" e confronto con la media degli ultimi 3 mesi (MIGLIORIE-GRAFICHE G2, `docs/CONFRONTO-MEDIA.md`). "Oggi" è il 30 ottobre.
extension HomeModelTests {
    func expenseCategories() async throws -> [OperationCategory] {
        try await Self.first(database.categories.observeCategories(includingArchived: false)).filter { $0.kind == .expense }
    }

    func spend(_ amount: Int64, on category: OperationCategory, date: String = "2026-10-10") async throws {
        try await database.operations.create(OperationDraft(
            kind: .expense,
            amount: amount,
            date: try #require(Day(string: date)),
            accountID: account.id,
            categoryID: category.id
        ))
    }

    /// Come la vista: il confronto si legge quando si conosce il primo movimento, che decide i mesi di riferimento.
    func loadedModel(expectingCategories count: Int, month: YearMonth? = nil) async throws -> (HomeModel, [Task<Void, Never>]) {
        let model = makeModel()
        if let month { model.select(month) }
        let first = Task { await model.observeFirstMovement() }
        try await waitUntil { model.firstMovement != nil }
        let tasks = [
            first,
            Task { await model.observeCategoryTotals() },
            Task { await model.observeComparisonTotals() },
        ]
        try await waitUntil { model.expenseCategories.count == count }
        return (model, tasks)
    }

    @Test func categoriesWithinTheLimitAreAllShown() async throws {
        let categories = try await expenseCategories()
        for (index, category) in categories.prefix(4).enumerated() {
            try await spend(Int64(100 * (index + 1)), on: category)
        }
        let (model, tasks) = try await loadedModel(expectingCategories: 4)
        defer { tasks.forEach { $0.cancel() } }

        let rows = model.categoryRows(limit: 4)
        #expect(rows.shown.map(\.amount) == [400, 300, 200, 100])
        #expect(rows.others == nil, "Con 4 categorie e 4 righe non serve raggruppare")
    }

    @Test func extraCategoriesAreGroupedAtTheBottom() async throws {
        let categories = try await expenseCategories()
        for (index, category) in categories.prefix(6).enumerated() {
            try await spend(Int64(100 * (index + 1)), on: category)
        }
        let (model, tasks) = try await loadedModel(expectingCategories: 6)
        defer { tasks.forEach { $0.cancel() } }

        let rows = model.categoryRows(limit: 4)
        #expect(rows.shown.map(\.amount) == [600, 500, 400])
        #expect(rows.others == CategoryRows.Others(count: 3, amount: 600))
        #expect(model.largestCategoryAmount == 600)

        let accessible = model.categoryRows(limit: 3)
        #expect(accessible.shown.count == 2)
        #expect(accessible.others?.count == 4)
    }

    @Test func equalAmountsAreOrderedByName() async throws {
        let categories = try await expenseCategories()
        let pair = Array(categories.prefix(2))
        for category in pair {
            try await spend(100, on: category)
        }
        let (model, tasks) = try await loadedModel(expectingCategories: 2)
        defer { tasks.forEach { $0.cancel() } }

        let sortedNames = pair.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        #expect(model.expenseCategories.map(\.name) == sortedNames)
    }

    @Test func spendingComparesWithTheAverageOfThreeMonths() async throws {
        let category = try #require(try await expenseCategories().first)
        // Settembre, agosto e luglio fino al 30: 100 + 200 + 300, media 200.
        try await spend(100, on: category, date: "2026-09-05")
        try await spend(200, on: category, date: "2026-08-05")
        try await spend(300, on: category, date: "2026-07-05")
        try await spend(999, on: category, date: "2026-07-31")
        try await spend(150, on: category, date: "2026-10-05")

        let (model, tasks) = try await loadedModel(expectingCategories: 1)
        defer { tasks.forEach { $0.cancel() } }
        try await waitUntil { model.spendingChange == .percent(-25) }
        #expect(model.comparison?.isPartial == true)
    }
}

extension HomeModelTests {
    @Test func noHistoryMeansNoComparison() async throws {
        let category = try #require(try await expenseCategories().first)
        try await spend(150, on: category, date: "2026-10-05")
        let (model, tasks) = try await loadedModel(expectingCategories: 1)
        defer { tasks.forEach { $0.cancel() } }
        #expect(model.comparison == nil)
        #expect(model.spendingChange == nil)
    }

    @Test func categoryChangesOnlyForConcludedMonths() async throws {
        let category = try #require(try await expenseCategories().first)
        try await spend(100, on: category, date: "2026-08-05")
        try await spend(100, on: category, date: "2026-09-05")
        try await spend(112, on: category, date: "2026-10-05")
        let (model, tasks) = try await loadedModel(expectingCategories: 1)
        defer { tasks.forEach { $0.cancel() } }
        try await waitUntil { model.spendingChange != nil }
        // Ottobre è in corso: la variazione sta nel riepilogo, non nelle righe.
        let october = try #require(model.expenseCategories.first)
        #expect(model.change(of: october) == nil)

        // Settembre è concluso, con il solo agosto come storico: 100 contro 100.
        let (september, septemberTasks) = try await loadedModel(
            expectingCategories: 1,
            month: YearMonth(year: 2026, month: 9)
        )
        defer { septemberTasks.forEach { $0.cancel() } }
        try await waitUntil { september.spendingChange != nil }
        let septemberRow = try #require(september.expenseCategories.first)
        #expect(september.change(of: septemberRow) == .percent(0))
    }
}

extension HomeModelTests {
    /// Con il mese in corso le categorie contano fino a oggi (`docs/HOME-CATEGORIE.md`). "Oggi" è il 30 ottobre.
    @Test func currentMonthCategoriesStopAtToday() async throws {
        let category = try #require(try await expenseCategories().first)
        try await spend(100, on: category, date: "2026-10-10")
        try await spend(500, on: category, date: "2026-10-31")
        let (model, tasks) = try await loadedModel(expectingCategories: 1)
        defer { tasks.forEach { $0.cancel() } }
        #expect(model.spending == 100)
    }
}
