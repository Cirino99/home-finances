import Foundation
import Testing
@testable import Core

struct CalendarTypesTests {
    @Test(arguments: [
        (2026, 1, 31), (2026, 2, 28), (2024, 2, 29), (2000, 2, 29), (1900, 2, 28), (2026, 4, 30), (2026, 12, 31),
    ])
    func lastDayOfMonth(year: Int, month: Int, expected: Int) throws {
        let yearMonth = try #require(YearMonth(year: year, month: month))
        #expect(yearMonth.dayCount == expected)
        #expect(yearMonth.lastDay.day == expected)
        #expect(yearMonth.firstDay.day == 1)
    }

    @Test func rejectsImpossibleDates() {
        #expect(Day(year: 2026, month: 2, day: 29) == nil)
        #expect(Day(year: 2026, month: 13, day: 1) == nil)
        #expect(Day(year: 2026, month: 4, day: 31) == nil)
        #expect(Day(year: 2026, month: 1, day: 0) == nil)
        #expect(YearMonth(year: 2026, month: 0) == nil)
    }

    @Test func parsesAndFormatsStrings() {
        #expect(Day(string: "2026-10-30")?.string == "2026-10-30")
        #expect(Day(string: "2024-02-29") != nil)
        #expect(Day(string: "2026-02-30") == nil)
        #expect(Day(string: "2026-1-05") == nil)
        #expect(Day(string: "30/10/2026") == nil)
        #expect(YearMonth(string: "2026-03")?.string == "2026-03")
        #expect(YearMonth(string: "2026-13") == nil)
    }

    @Test func movesAcrossYearBoundaries() {
        #expect(YearMonth(year: 2026, month: 12)?.next == YearMonth(year: 2027, month: 1))
        #expect(YearMonth(year: 2026, month: 1)?.previous == YearMonth(year: 2025, month: 12))
    }

    @Test func ordersChronologically() throws {
        let earlier = try #require(Day(string: "2025-12-31"))
        let later = try #require(Day(string: "2026-01-01"))
        #expect(earlier < later)
        #expect(earlier.yearMonth < later.yearMonth)
    }

    /// Il dispositivo può usare un altro calendario: le date dell'app restano gregoriane.
    @Test(arguments: [
        Calendar.Identifier.buddhist, .japanese, .hebrew, .islamicCivil, .persian, .chinese,
    ])
    func alwaysUsesGregorianDates(identifier: Calendar.Identifier) throws {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let date = try #require(gregorian.date(from: DateComponents(year: 2026, month: 3, day: 15, hour: 12)))

        let day = Day(containing: date, calendar: calendar)

        #expect(day.string == "2026-03-15")
        #expect(day.yearMonth == YearMonth(year: 2026, month: 3))
        #expect(YearMonth(containing: date, calendar: calendar).string == "2026-03")
        #expect(day.date(in: calendar) == gregorian.startOfDay(for: date))
    }

    /// Nel calendario ebraico Adar I è il mese 13, che non esiste nel gregoriano: non deve far crashare.
    @Test func hebrewLeapMonthDoesNotCrash() throws {
        var hebrew = Calendar(identifier: .hebrew)
        hebrew.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        // Febbraio 2027 cade in un anno ebraico bisestile.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = hebrew.timeZone
        let date = try #require(gregorian.date(from: DateComponents(year: 2027, month: 2, day: 20, hour: 12)))

        #expect(Day(containing: date, calendar: hebrew).yearMonth.string == "2027-02")
    }

    @Test func extremeYearsStayInRange() {
        let farPast = Date(timeIntervalSinceReferenceDate: -100_000_000_000)
        #expect(Day(containing: farPast).yearMonth.year >= 1)
        let farFuture = Date(timeIntervalSinceReferenceDate: 1_000_000_000_000)
        #expect(Day(containing: farFuture).yearMonth.year <= 9999)
    }

    /// Lo stesso istante cade in mesi diversi a seconda del fuso: conta quello del dispositivo (§ 6.4).
    @Test func currentMonthDependsOnDeviceTimeZone() throws {
        let instant = Date(timeIntervalSince1970: 1_798_761_600) // 2027-01-01 00:00 UTC
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))

        #expect(YearMonth(containing: instant, calendar: utc) == YearMonth(year: 2027, month: 1))
        #expect(YearMonth(containing: instant, calendar: newYork) == YearMonth(year: 2026, month: 12))
    }
}

/// Confronto con la media degli ultimi 3 mesi, o con l'anno precedente (`docs/CONFRONTO-MEDIA.md`).
struct PeriodComparisonTests {
    func day(_ text: String) throws -> Day {
        try #require(Day(string: text))
    }

    func range(_ first: String, _ last: String) throws -> DayRange {
        DayRange(first: try day(first), last: try day(last))
    }

    func december() throws -> StatisticsPeriod {
        .month(try #require(YearMonth(year: 2026, month: 12)))
    }

    @Test func concludedMonthUsesThreeWholeMonths() throws {
        let november = StatisticsPeriod.month(try #require(YearMonth(year: 2026, month: 11)))
        let comparison = try #require(november.comparison(today: try day("2026-12-08"), firstMovement: try day("2020-01-01")))
        #expect(comparison.ranges == [
            try range("2026-10-01", "2026-10-31"),
            try range("2026-09-01", "2026-09-30"),
            try range("2026-08-01", "2026-08-31"),
        ])
        #expect(!comparison.isPartial)
        #expect(comparison.isMonthly)
    }

    @Test func currentMonthUsesTheSameDayOfEachMonth() throws {
        let comparison = try #require(try december().comparison(today: try day("2026-12-15"), firstMovement: try day("2020-01-01")))
        #expect(comparison.ranges == [
            try range("2026-11-01", "2026-11-15"),
            try range("2026-10-01", "2026-10-15"),
            try range("2026-09-01", "2026-09-15"),
        ])
        #expect(comparison.isPartial)
        #expect(comparison.lastDay == (try day("2026-11-15")))
    }

    @Test func shortMonthUsesItsLastDay() throws {
        let may = StatisticsPeriod.month(try #require(YearMonth(year: 2026, month: 5)))
        let comparison = try #require(may.comparison(today: try day("2026-05-30"), firstMovement: try day("2020-01-01")))
        #expect(comparison.ranges.map(\.last) == [try day("2026-04-30"), try day("2026-03-30"), try day("2026-02-28")])
    }

    @Test func withoutHistoryThereIsNoComparison() throws {
        #expect(try december().comparison(today: try day("2026-12-15"), firstMovement: nil) == nil)
        #expect(try december().comparison(today: try day("2026-12-15"), firstMovement: try day("2026-12-02")) == nil)
    }

    @Test func shortHistoryUsesOnlyTheAvailableMonths() throws {
        let one = try #require(try december().comparison(today: try day("2026-12-31"), firstMovement: try day("2026-11-20")))
        #expect(one.periods.count == 1)
        let two = try #require(try december().comparison(today: try day("2026-12-31"), firstMovement: try day("2026-10-05")))
        #expect(two.periods.count == 2)
        #expect(two.average(of: 300) == 150)
    }

    @Test func yearComparesWithThePreviousYear() throws {
        let comparison = try #require(StatisticsPeriod.year(2025).comparison(today: try day("2026-12-08"), firstMovement: try day("2020-01-01")))
        #expect(comparison.periods == [.year(2024)])
        #expect(comparison.ranges == [try range("2024-01-01", "2024-12-31")])
        #expect(!comparison.isMonthly)
    }

    @Test func averageDividesByThePeriods() throws {
        let comparison = try #require(try december().comparison(today: try day("2026-12-31"), firstMovement: try day("2020-01-01")))
        #expect(comparison.average(of: 300) == 100)
        #expect(comparison.average(of: 100) == 33)
    }

    @Test func percentChange() {
        #expect(PercentChange(current: 92, previous: 100) == .percent(-8))
        #expect(PercentChange(current: 100, previous: 100) == .percent(0))
        #expect(PercentChange(current: 50, previous: 0) == .new)
        #expect(PercentChange(current: 0, previous: 0) == nil)
        #expect(PercentChange(current: 0, previous: 40) == .percent(-100))
    }

    @Test func rangeUntilTodayStopsTheCurrentPeriod() throws {
        #expect(try december().range(until: try day("2026-12-15")) == (try range("2026-12-01", "2026-12-15")))
        #expect(try december().range(until: try day("2026-12-31")) == (try range("2026-12-01", "2026-12-31")))
        #expect(try december().range(until: try day("2027-01-10")) == (try range("2026-12-01", "2026-12-31")))
    }

    @Test func changesWithinTwoPercentAreInLine() {
        #expect(PercentChange.percent(2).isInLine)
        #expect(PercentChange.percent(-2).isInLine)
        #expect(!PercentChange.percent(3).isInLine)
        #expect(!PercentChange.new.isInLine)
    }
}

/// Medie e variazioni per categoria, con e senza investimenti (`docs/CONFRONTO-MEDIA.md`).
struct ComparisonTotalsTests {
    func category(_ name: String) -> OperationCategory {
        OperationCategory(
            id: CategoryID(), name: name, kind: .expense, symbol: "cart", color: .green,
            isArchived: false, sortOrder: 0, createdAt: Date(), updatedAt: Date()
        )
    }

    func comparison() throws -> PeriodComparison {
        let december = StatisticsPeriod.month(try #require(YearMonth(year: 2026, month: 12)))
        let today = try #require(Day(string: "2026-12-31"))
        return try #require(december.comparison(today: today, firstMovement: Day(string: "2020-01-01")))
    }

    @Test func absentCategoryCountsZeroAndNewOnesAreNew() throws {
        let groceries = category("Spesa")
        let gifts = category("Regali")
        let totals = ComparisonTotals(comparison: try comparison(), sums: [
            CategoryTotal(category: groceries, kind: .expense, amount: 300, count: 3),
        ])
        #expect(totals.average(of: CategoryTotal(category: groceries, kind: .expense, amount: 0, count: 0)) == 100)
        #expect(totals.change(of: CategoryTotal(category: groceries, kind: .expense, amount: 112, count: 1)) == .percent(12))
        #expect(totals.change(of: CategoryTotal(category: gifts, kind: .expense, amount: 50, count: 1)) == .new)
    }

    @Test func investmentsFollowTheSwitch() throws {
        let groceries = category("Spesa")
        let totals = ComparisonTotals(comparison: try comparison(), sums: [
            CategoryTotal(category: groceries, kind: .expense, amount: 300, count: 3),
            CategoryTotal(category: nil, kind: .expense, amount: 600, count: 1),
        ])
        #expect(totals.average(of: .expense, includingInvestments: false) == 100)
        #expect(totals.average(of: .expense, includingInvestments: true) == 300)
    }
}

/// Saldi a fine mese per il grafico del conto (MIGLIORIE-GRAFICHE M5).
struct BalanceHistoryTests {
    func day(_ text: String) throws -> Day {
        try #require(Day(string: text))
    }

    @Test func monthEndBalancesCarryOverEmptyMonths() throws {
        let history = BalanceHistory(initialBalance: 100, steps: [
            BalanceStep(movement: .operation(OperationID()), date: try day("2026-09-10"), balance: 150),
            BalanceStep(movement: .operation(OperationID()), date: try day("2026-11-05"), balance: 120),
            BalanceStep(movement: .operation(OperationID()), date: try day("2026-11-25"), balance: 200),
        ])
        let points = history.monthEndBalances(count: 4, through: try #require(YearMonth(year: 2026, month: 12)))
        #expect(points.map(\.month.month) == [9, 10, 11, 12])
        #expect(points.map(\.balance) == [150, 150, 200, 200])
    }

    @Test func beforeTheFirstMovementTheBalanceIsTheInitialOne() throws {
        let history = BalanceHistory(initialBalance: 100, steps: [
            BalanceStep(movement: .operation(OperationID()), date: try day("2026-11-05"), balance: 120),
        ])
        #expect(history.balance(atEndOf: try day("2026-10-31")) == 100)
        #expect(history.balance(atEndOf: try day("2026-11-05")) == 120)
    }
}

/// Patrimonio a fine mese: liquidità e valore degli asset ai prezzi di allora (MIGLIORIE-GRAFICHE C2).
struct NetWorthHistoryTests {
    func day(_ text: String) throws -> Day {
        try #require(Day(string: text))
    }

    func trade(_ asset: AssetID, _ kind: AssetTradeKind, units: Int64, amount: Int64, on date: String) throws -> AssetTrade {
        AssetTrade(
            id: AssetTradeID(), assetID: asset, kind: kind, quantity: units * AssetUnits.perUnit, amount: amount,
            date: try day(date), note: nil, createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0)
        )
    }

    @Test func assetsUseTheLastPriceOrTheirCost() throws {
        let etf = AssetID()
        let gold = AssetID()
        let elsewhere = AssetID()
        let etfInstrument = InstrumentID()
        let goldInstrument = InstrumentID()
        // ETF: 2 quote per 200,00 € a settembre, prezzo 120,00 € da metà ottobre, una quota spostata a novembre su un
        // altro conto. Oro: già posseduto, registrato a ottobre, mai un prezzo: conta da sempre, al costo.
        let trades = [
            try trade(etf, .buy, units: 2, amount: 20_000, on: "2026-09-10"),
            try trade(gold, .opening, units: 1, amount: 5_000, on: "2026-10-01"),
        ]
        let transfer = AssetTransfer(
            id: AssetTransferID(), fromAssetID: etf, toAssetID: elsewhere, quantity: AssetUnits.perUnit,
            date: try day("2026-11-20"), note: nil,
            createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0)
        )
        let price = InstrumentPrice(
            instrumentID: etfInstrument, date: try day("2026-10-15"), price: 120 * AssetUnits.perUnit,
            source: .manual, updatedAt: Date(timeIntervalSince1970: 0)
        )
        let valuation = AssetValuation(
            trades: trades,
            transfers: [transfer],
            assets: [etf: etfInstrument, gold: goldInstrument],
            prices: [etfInstrument: [price]]
        )
        let history = BalanceHistory(
            initialBalance: 100_000,
            steps: [BalanceStep(movement: .assetTrade(trades[0].id), date: try day("2026-09-10"), balance: 80_000)],
            assets: valuation
        )

        let points = history.monthEndNetWorth(count: 3, through: try #require(YearMonth(year: 2026, month: 11)))
        #expect(points.map(\.liquidity) == [80_000, 80_000, 80_000])
        // Settembre: ETF senza prezzo, al costo, e l'oro già posseduto. Ottobre: 2 × 120 € più l'oro. Novembre: una
        // quota sola.
        #expect(points.map(\.investments) == [25_000, 29_000, 17_000])
        #expect(points.map(\.costValuedAssets) == [2, 1, 1])
        #expect(points.map(\.total) == [105_000, 109_000, 97_000])

        let trend = history.netWorthTrend(months: 2, through: try #require(YearMonth(year: 2026, month: 11)))
        #expect(trend.points.map(\.month.month) == [10, 11])
        #expect(trend.change == 97_000 - 105_000)
    }

    /// Un carico prima della sua data vale il prezzo del giorno del carico, o il primo dopo; mai il prezzo medio del
    /// carico, che serve solo al profitto.
    @Test func assetsAlreadyOwnedCountFromTheStartAtTheirFirstPrice() throws {
        let asset = AssetID()
        let instrument = InstrumentID()
        let opening = try trade(asset, .opening, units: 1, amount: 500_000, on: "2026-12-06")
        let price = InstrumentPrice(
            instrumentID: instrument, date: try day("2026-12-08"), price: 10_000 * AssetUnits.perUnit,
            source: .manual, updatedAt: Date(timeIntervalSince1970: 0)
        )
        let history = BalanceHistory(
            initialBalance: 0,
            steps: [],
            assets: AssetValuation(trades: [opening], transfers: [], assets: [asset: instrument], prices: [instrument: [price]])
        )
        let points = history.monthEndNetWorth(count: 3, through: try #require(YearMonth(year: 2026, month: 12)))
        #expect(points.map(\.investments) == [1_000_000, 1_000_000, 1_000_000])
        #expect(points.map(\.openingPricedAssets) == [1, 1, 0])
        #expect(points.map(\.costValuedAssets) == [0, 0, 0])

        // Senza nessun prezzo: il valore del carico stesso.
        let unpriced = BalanceHistory(
            initialBalance: 0,
            steps: [],
            assets: AssetValuation(trades: [opening], transfers: [], assets: [asset: instrument], prices: [:])
        )
        let costPoints = unpriced.monthEndNetWorth(count: 2, through: try #require(YearMonth(year: 2026, month: 12)))
        #expect(costPoints.map(\.investments) == [500_000, 500_000])
        #expect(costPoints.map(\.costValuedAssets) == [1, 1])
    }

    @Test func withoutAssetsTheNetWorthIsTheLiquidity() throws {
        let history = BalanceHistory(initialBalance: 500, steps: [])
        let points = history.monthEndNetWorth(count: 2, through: try #require(YearMonth(year: 2026, month: 12)))
        #expect(points.map(\.total) == [500, 500])
        #expect(points.allSatisfy { $0.costValuedAssets == 0 })
    }
}
