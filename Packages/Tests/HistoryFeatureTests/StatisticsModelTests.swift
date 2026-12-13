import Core
import Foundation
import Testing
@testable import HistoryFeature

/// Statistiche (§ 8.10). "Oggi" è il 15 dicembre 2026.
extension HistoryModelsTests {
    func statisticsModel(_ period: StatisticsPeriod) throws -> StatisticsModel {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12)))
        return StatisticsModel(period: period, repositories: repositories, now: now, calendar: calendar)
    }

    func month(_ year: Int, _ month: Int) throws -> YearMonth {
        try #require(YearMonth(year: year, month: month))
    }

    @Test func statisticsStopAtTheCurrentPeriod() async throws {
        let model = try statisticsModel(.month(try month(2026, 11)))
        #expect(model.canGoToNext)
        model.goToNext()
        #expect(model.period == .month(try month(2026, 12)))
        #expect(!model.canGoToNext)
        model.goToNext()
        #expect(model.period == .month(try month(2026, 12)))

        model.granularity = .year
        #expect(model.period == .year(2026))
        #expect(!model.canGoToNext)
        model.goToPrevious()
        #expect(model.period == .year(2025))

        // Tornando al mese si ritrova lo stesso mese, nell'anno scelto.
        model.granularity = .month
        #expect(model.period == .month(try month(2025, 12)))
        model.goToCurrentPeriod()
        #expect(model.period == .month(try month(2026, 12)))
    }

    @Test func statisticsFromAYearStartAtItsLastMonth() async throws {
        let past = try statisticsModel(.year(2024))
        past.granularity = .month
        #expect(past.period == .month(try month(2024, 12)))

        let current = try statisticsModel(.year(2026))
        current.granularity = .month
        #expect(current.period == .month(try month(2026, 12)))
    }

    @Test func statisticsShowTheChosenKindWithShares() async throws {
        try await add(.expense, amount: 300, on: "2026-12-01")
        try await add(.expense, amount: 100, on: "2026-12-02")
        try await add(.income, amount: 50, on: "2026-12-03")
        try await add(.expense, amount: 1_000, on: "2026-11-30")

        let model = try statisticsModel(.month(try month(2026, 12)))
        let task = Task { await model.observeTotals() }
        defer { task.cancel() }
        try await waitUntil { model.hasLoaded }

        #expect(model.rows.map(\.amount) == [400])
        #expect(model.total == 400)
        #expect(model.rows.first.map(model.share(of:)) == 1)

        model.kind = .income
        #expect(model.rows.map(\.amount) == [50])
        #expect(model.rows.first?.category == income)
    }
}

/// Investimenti esclusi di default (MIGLIORIE-GRAFICHE S4).
extension HistoryModelsTests {
    @Test func statisticsExcludeInvestmentsUnlessAsked() async throws {
        // Senza liquidità sul conto l'acquisto non si può registrare.
        try await add(.income, amount: 1_000, on: "2026-12-01")
        try await add(.expense, amount: 300, on: "2026-12-01")
        try await database.assets.createAsset(
            AssetDraft(name: "ETF", symbol: "ETF", kind: .etf),
            in: account.id,
            firstTrade: AssetTradeDraft(
                kind: .buy, quantity: 2 * AssetUnits.perUnit, amount: 200, date: try #require(Day(string: "2026-12-02"))
            )
        )

        let model = try statisticsModel(.month(try month(2026, 12)))
        let task = Task { await model.observeTotals() }
        defer { task.cancel() }
        try await waitUntil { model.hasLoaded && model.investmentAmount > 0 }

        #expect(!model.includesInvestments)
        #expect(model.rows.map(\.amount) == [300])
        #expect(model.total == 300)
        #expect(model.investmentAmount == 200)

        model.includesInvestments = true
        #expect(model.rows.map(\.amount) == [300, 200])
        #expect(model.total == 500)

        model.kind = .income
        #expect(model.investmentAmount == 0)
    }
}

/// Confronto con la media degli ultimi 3 mesi (`docs/CONFRONTO-MEDIA.md`). "Oggi" è il 15 dicembre 2026.
extension HistoryModelsTests {
    @Test func currentMonthComparesUpToTodayWithTheAverage() async throws {
        // Settembre, ottobre e novembre: 100 ciascuno entro il 15, più una spesa dopo il 15 che non conta.
        try await add(.expense, amount: 100, on: "2026-09-05")
        try await add(.expense, amount: 100, on: "2026-10-05")
        try await add(.expense, amount: 100, on: "2026-11-05")
        try await add(.expense, amount: 900, on: "2026-11-20")
        // Dicembre: 100 fino a oggi e 500 registrati per il 20.
        try await add(.expense, amount: 100, on: "2026-12-05")
        try await add(.expense, amount: 500, on: "2026-12-20")

        let model = try statisticsModel(.month(try month(2026, 12)))
        let first = Task { await model.observeFirstMovement() }
        try await waitUntil { model.firstMovement != nil }
        let tasks = [
            first,
            Task { await model.observeTotals() },
            Task { await model.observeComparisonTotals() },
            Task { await model.observeComparedTotals() },
        ]
        defer { tasks.forEach { $0.cancel() } }
        try await waitUntil { model.totalChange != nil && model.hasLoaded }

        // Le righe mostrano tutto il mese; il confronto usa solo fino a oggi: 100 contro una media di 100.
        #expect(model.total == 600)
        #expect(model.averageTotal == 100)
        #expect(model.totalChange == .percent(0))
        #expect(model.comparison?.periods.count == 3)
    }

    @Test func statisticsWithoutHistoryHaveNoComparison() async throws {
        try await add(.expense, amount: 100, on: "2026-12-05")
        let model = try statisticsModel(.month(try month(2026, 12)))
        let first = Task { await model.observeFirstMovement() }
        defer { first.cancel() }
        try await waitUntil { model.firstMovement != nil }
        #expect(model.comparison == nil)
        #expect(model.totalChange == nil)
    }
}

/// Statistiche del Mac (MIGLIORIE-GRAFICHE M6): variazione in euro, periodo precedente, andamento e vista Anno.
/// "Oggi" è il 15 dicembre 2026.
extension HistoryModelsTests {
    @Test func pastMonthShowsDifferenceAverageAndPreviousMonth() async throws {
        try await add(.expense, amount: 100, on: "2026-08-05")
        try await add(.expense, amount: 100, on: "2026-09-05")
        try await add(.expense, amount: 40, on: "2026-10-05")
        try await add(.expense, amount: 160, on: "2026-11-05")

        let model = try statisticsModel(.month(try month(2026, 11)))
        let first = Task { await model.observeFirstMovement() }
        try await waitUntil { model.firstMovement != nil }
        let tasks = [
            first,
            Task { await model.observeTotals() },
            Task { await model.observeComparisonTotals() },
            Task { await model.observePreviousTotals() },
        ]
        defer { tasks.forEach { $0.cancel() } }
        let row = try await waitForRow(model)
        try await waitUntil { model.totalChange != nil && model.previousAmount(of: row) != nil }

        // Agosto, settembre e ottobre: media 80; novembre 160, cioè +80 €.
        #expect(model.averageTotal == 80)
        #expect(model.totalDifference == 80)
        #expect(model.totalChange == .percent(100))
        #expect(model.average(of: row) == 80)
        // La colonna facoltativa: ottobre intero.
        #expect(model.previousAmount(of: row) == 40)
    }

    @Test func trendFollowsTheShownPeriod() async throws {
        try await add(.income, amount: 1_000, on: "2026-03-10")
        try await add(.expense, amount: 200, on: "2026-03-11")
        try await add(.expense, amount: 50, on: "2025-12-01")

        let model = try statisticsModel(.month(try month(2026, 12)))
        let tasks = [
            Task { await model.observeMonthlyTotals() },
            Task { await model.observeYearlyTotals() },
        ]
        defer { tasks.forEach { $0.cancel() } }
        try await waitUntil { model.monthlyTotals.count == 2 && model.yearlyTotals.count == 2 }

        // I 12 mesi fino a quello mostrato, anche vuoti.
        #expect(model.trendMonths.first?.month == (try month(2026, 1)))
        #expect(model.trendMonths.last?.month == (try month(2026, 12)))
        #expect(model.trendMonths.count == 12)
        let marchMonth = try month(2026, 3)
        let march = try #require(model.trendMonths.first { $0.month == marchMonth })
        #expect(march.totals == PeriodTotals(income: 1_000, expense: 200))

        model.goToPrevious()
        #expect(model.trendMonths.first?.month == (try month(2025, 12)))
        #expect(model.trendMonths.first?.totals.expense == 50)

        // Vista Anno: gennaio-dicembre dell'anno, e i mesi fino a quello in corso nella tabella.
        model.show(.year(2026))
        #expect(model.trendMonths.map(\.month) == (1...12).compactMap { YearMonth(year: 2026, month: $0) })
        #expect(model.monthsOfYear.count == 12)
        #expect(model.yearlyTotals.map(\.year) == [2026, 2025])
    }

    private func waitForRow(_ model: StatisticsModel) async throws -> CategoryTotal {
        try await waitUntil { !model.rows.isEmpty }
        return try #require(model.rows.first)
    }
}

/// Anche "Acquisti di asset" e "Vendite di asset" si aprono, come le categorie (§ 8.10).
extension HistoryModelsTests {
    @Test func everyStatisticsRowOpensItsMovements() async throws {
        let period = StatisticsPeriod.month(try month(2026, 12))
        let model = try statisticsModel(period)
        let buys = CategoryTotal(category: nil, kind: .expense, amount: 200, count: 1)
        let sells = CategoryTotal(category: nil, kind: .income, amount: 120, count: 1)
        let groceries = CategoryTotal(category: expense, kind: .expense, amount: 50, count: 1)

        #expect(model.route(for: buys) == .assetTrades(.buy, period))
        #expect(model.route(for: sells) == .assetTrades(.sell, period))
        #expect(model.route(for: groceries) == .category(expense.id, period))

        // La vista dei soli acquisti non ha i filtri Tipo e Categoria, che li escluderebbero.
        let list = OperationListModel(period: period, category: nil, assetTradeKind: .buy, repositories: repositories)
        #expect(!list.showsKindAndCategoryFilters)
        #expect(list.isCategoryView)
        #expect(!list.isMonthView)
        #expect(list.query.assetTradeKind == .buy)
    }
}
