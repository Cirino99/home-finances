import Core
import DesignSystem
import Foundation
import Testing
@testable import HistoryFeature

/// Movimenti del Mac in tabella (MIGLIORIE-GRAFICHE M2). "Oggi" è il 15 dicembre 2026.
extension HistoryModelsTests {
    func tableModel() throws -> MovementTableModel {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12)))
        return MovementTableModel(repositories: repositories, now: now, calendar: calendar, searchDelay: .zero)
    }

    func loadTable(_ model: MovementTableModel, expecting count: Int) async throws {
        let task = Task { await model.observeItems() }
        defer { task.cancel() }
        try await waitUntil { model.hasLoaded && model.items.count == count }
    }

    @Test func tableShowsOneMonthAndMovesBetweenMonths() async throws {
        try await add(.expense, amount: 100, on: "2026-12-02")
        try await add(.expense, amount: 200, on: "2026-11-20")

        let model = try tableModel()
        #expect(model.query.period == .month(try #require(YearMonth(year: 2026, month: 12))))
        try await loadTable(model, expecting: 1)
        #expect(!model.canGoToNextMonth, "Niente mesi futuri")

        model.goToPreviousMonth()
        #expect(model.query.period == .month(try #require(YearMonth(year: 2026, month: 11))))
        // Finché la lettura di novembre non arriva restano le righe di dicembre, anche loro una sola:
        // si aspetta la riga giusta, non solo il loro numero.
        let task = Task { await model.observeItems() }
        defer { task.cancel() }
        try await waitUntil { model.items.first?.signedAmount(for: nil) == -200 }
        #expect(model.items.count == 1)
    }

    @Test func searchLooksInAllPeriodsUnlessScopedToTheMonth() async throws {
        try await add(.expense, amount: 100, on: "2026-12-02", note: "Caffè")
        try await add(.expense, amount: 200, on: "2025-03-20", note: "Caffè in viaggio")
        try await add(.expense, amount: 300, on: "2026-12-03", note: "Pane")

        let model = try tableModel()
        model.searchText = "caffè"
        #expect(model.showsAllPeriods)
        #expect(model.query.period == nil)
        try await loadTable(model, expecting: 2)

        model.scope = .month
        #expect(!model.showsAllPeriods)
        #expect(model.query.period == .month(try #require(YearMonth(year: 2026, month: 12))))
        try await loadTable(model, expecting: 1)

        // Cancellando la ricerca si torna al mese, con tutti i suoi movimenti.
        model.searchText = ""
        #expect(!model.isSearching)
        try await loadTable(model, expecting: 2)
    }

    @Test func searchTotalsCoverAllResults() async throws {
        try await add(.expense, amount: 100, on: "2026-12-02", note: "Caffè")
        try await add(.income, amount: 50, on: "2025-03-20", note: "Caffè rimborsato")

        let model = try tableModel()
        model.searchText = "caffè"
        let task = Task { await model.observeSearchTotals() }
        defer { task.cancel() }
        try await waitUntil { model.searchTotals != nil }
        #expect(model.searchTotals?.count == 2)
        #expect(model.searchTotals?.income == 50)
        #expect(model.searchTotals?.expense == 100)
    }

    @Test func typeFilterNarrowsTheMonth() async throws {
        let savings = try await addSavings()
        try await add(.expense, amount: 100, on: "2026-12-02")
        try await transfer(500, on: "2026-12-03", from: account, to: savings)

        let model = try tableModel()
        model.filter = .transfers
        #expect(model.query.kind == .transfer)
        try await loadTable(model, expecting: 1)
        guard case .transfer = model.items.first else {
            Issue.record("Atteso un trasferimento")
            return
        }
    }

    @Test func tableRowsAndSelectionTotals() async throws {
        let savings = try await addSavings()
        try await add(.expense, amount: 100, on: "2026-12-02", note: "Esselunga")
        try await add(.income, amount: 250, on: "2026-12-01")
        try await transfer(500, on: "2026-12-03", from: account, to: savings)

        let model = try tableModel()
        try await loadTable(model, expecting: 3)
        let rows = model.items.map { MovementTableRow($0) }

        let groceries = try #require(rows.first { $0.description == "Esselunga" })
        #expect(groceries.amount == -100)
        #expect(groceries.isOperation)
        let moved = try #require(rows.first { !$0.isOperation })
        #expect(moved.account == "—")
        #expect(moved.amount == 500, "Un trasferimento non ha segno")

        // I trasferimenti non contano nei totali, come nel mese.
        let totals = MovementTotals(model.items)
        #expect(totals.count == 3)
        #expect(totals.income == 250)
        #expect(totals.expense == 100)
    }
}

/// Le pillole Categoria e Conto dei Movimenti del Mac (MIGLIORIE-GRAFICHE G4).
extension HistoryModelsTests {
    @Test func tableFiltersByCategoryAndAccount() async throws {
        try await add(.expense, amount: 100, on: "2026-12-02")
        try await add(.income, amount: 300, on: "2026-12-03")

        let model = try tableModel()
        let tasks = [
            Task { await model.observeCategories() },
            Task { await model.observeCurrency() },
        ]
        defer { tasks.forEach { $0.cancel() } }
        try await loadTable(model, expecting: 2)
        try await waitUntil { !model.categories.isEmpty }

        model.categoryID = expense.id
        #expect(model.query.categoryID == expense.id)
        let task = Task { await model.observeItems() }
        defer { task.cancel() }
        try await waitUntil { model.items.count == 1 && model.items.first?.signedAmount(for: nil) == -100 }

        // Con i trasferimenti nessuna categoria ha senso: la pillola si toglie da sola.
        model.filter = .transfers
        #expect(model.categoryID == nil)
        #expect(model.visibleCategories.isEmpty)

        model.accountID = account.id
        #expect(model.query.accountID == account.id)
    }
}
