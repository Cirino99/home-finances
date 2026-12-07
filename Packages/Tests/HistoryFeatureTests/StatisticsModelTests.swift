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
