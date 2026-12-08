import Testing
@testable import Core

/// Scorciatoie del router verso lo Storico (MIGLIORIE-GRAFICHE G2, M1).
@MainActor
struct AppRouterHistoryTests {
    func december() throws -> StatisticsPeriod {
        .month(try #require(YearMonth(year: 2026, month: 12)))
    }

    @Test func changingSegmentEmptiesThePath() throws {
        let router = AppRouter()
        router.historyPath = [.year(2026)]
        router.historySegment = .months
        #expect(router.historyPath.isEmpty)

        // Lo stesso segmento non tocca il percorso.
        router.historyPath = [.year(2026)]
        router.historySegment = .months
        #expect(router.historyPath == [.year(2026)])
    }

    @Test func categoryFromHomeAlwaysOpensOverTheStatistics() throws {
        let category = CategoryID()
        for segment in [HistorySegment.operations, .months, .statistics] {
            let router = AppRouter()
            router.selectedTab = .home
            router.historySegment = segment
            router.historyPath = [.year(2025)]

            router.showCategory(category, in: try december())

            #expect(router.selectedTab == .history)
            #expect(router.historySegment == .statistics)
            #expect(router.historyPath == [.category(category, try december())], "Da \(segment)")
            #expect(router.pendingStatisticsPeriod == (try december()))
        }
    }

    @Test func allCategoriesOpenTheStatisticsOfThePeriod() throws {
        let router = AppRouter()
        router.historyPath = [.year(2025)]
        router.showStatistics(try december())
        #expect(router.selectedTab == .history)
        #expect(router.historySegment == .statistics)
        #expect(router.historyPath.isEmpty)
        #expect(router.pendingStatisticsPeriod == (try december()))
    }

    /// Un mese della vista Anno delle Statistiche del Mac (MIGLIORIE-GRAFICHE M6).
    @Test func monthFromTheStatisticsOpensTheMovements() throws {
        let month = try #require(YearMonth(year: 2026, month: 3))
        let router = AppRouter()
        router.historySegment = .statistics
        router.historyPath = [.year(2026)]

        router.showMovements(in: month)

        #expect(router.selectedTab == .history)
        #expect(router.historySegment == .operations)
        #expect(router.historyPath.isEmpty)
        #expect(router.pendingMovementsMonth == month)
    }

    /// Il patrimonio in fondo alla sidebar del Mac (MIGLIORIE-GRAFICHE C2).
    @Test func netWorthOpensTheSummary() {
        let router = AppRouter()
        router.selectedTab = .accounts
        router.homePath = [.operation(OperationID())]

        router.showNetWorth()

        #expect(router.selectedTab == .home)
        #expect(router.homePath.isEmpty)
        #expect(router.isNetWorthPending)
    }
}
