import Foundation
import Testing
@testable import Core

/// Regole dei prezzi dell'anagrafica (PIANO-ANAGRAFICA-ASSET § 2.4).
struct InstrumentPricingTests {
    let instrument = InstrumentID()
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func day(_ day: Int) -> Day {
        Day(year: 2026, month: 1, day: day)!
    }

    func price(_ units: Int64, day: Int, source: InstrumentPriceSource = .manual) -> InstrumentPrice {
        InstrumentPrice(instrumentID: instrument, date: self.day(day), price: units, source: source, updatedAt: start)
    }

    /// Quantità intere; `amount` in unità minori.
    func trade(_ kind: AssetTradeKind, _ quantity: Int64, _ amount: Int64, day: Int, order: Int = 0) -> AssetTrade {
        AssetTrade(
            id: AssetTradeID(),
            assetID: AssetID(),
            kind: kind,
            quantity: quantity * AssetUnits.perUnit,
            amount: amount,
            date: self.day(day),
            note: nil,
            createdAt: start.addingTimeInterval(TimeInterval(order)),
            updatedAt: start
        )
    }

    @Test func currentPriceIsTheLatestByDate() {
        let prices = [price(100, day: 3), price(300, day: 10), price(200, day: 5)]
        #expect(InstrumentPricing.current(of: prices)?.price == 300)
        #expect(InstrumentPricing.current(of: []) == nil)
    }

    @Test func manualPriceWinsOverTradesOfTheSameDay() {
        let trades = [trade(.buy, 10, 100_000, day: 4)]
        let result = InstrumentPricing.price(on: day(4), manual: 42 * AssetUnits.perUnit, trades: trades)
        #expect(result?.price == 42 * AssetUnits.perUnit)
        #expect(result?.source == .manual)
    }

    @Test func withoutManualPriceTheLatestTradeOfTheDayWins() {
        // Due acquisti nello stesso giorno, anche di conti diversi: vale l'ultimo, 10 a 120 €.
        let trades = [
            trade(.buy, 10, 100_000, day: 4, order: 0),
            trade(.sell, 10, 120_000, day: 4, order: 1),
            trade(.buy, 10, 150_000, day: 5),
        ]
        let result = InstrumentPricing.price(on: day(4), manual: nil, trades: trades)
        #expect(result?.price == 120 * AssetUnits.perUnit)
        #expect(result?.source == .trade)
    }

    @Test func openingsAreNotAMarketPrice() {
        let trades = [trade(.opening, 10, 100_000, day: 4)]
        #expect(InstrumentPricing.price(on: day(4), manual: nil, trades: trades) == nil)
    }

    @Test func dayWithoutPricesHasNone() {
        let trades = [trade(.buy, 10, 100_000, day: 3)]
        #expect(InstrumentPricing.price(on: day(4), manual: nil, trades: trades) == nil)
    }
}

/// Lo strumento messo insieme su tutti i conti (PIANO-ANAGRAFICA-ASSET § 2.5).
struct InstrumentSummaryTests {
    let instrument = Instrument(
        id: InstrumentID(),
        name: "Vanguard FTSE All-World",
        symbol: "VWCE",
        kind: .etf,
        currency: "EUR",
        isArchived: false,
        createdAt: Date(timeIntervalSince1970: 0),
        updatedAt: Date(timeIntervalSince1970: 0)
    )

    func position(_ quantity: Int64, cost: Int64) throws -> AssetPosition {
        var position = AssetPosition()
        try position.apply(.buy, quantity: quantity * AssetUnits.perUnit, amount: cost)
        return position
    }

    func price(_ units: Int64) -> InstrumentPrice {
        InstrumentPrice(
            instrumentID: instrument.id,
            date: Day(year: 2026, month: 1, day: 1)!,
            price: units * AssetUnits.perUnit,
            source: .manual,
            updatedAt: Date(timeIntervalSince1970: 0)
        )
    }

    @Test func positionsOfAllAccountsAddUp() throws {
        // 10 a 100 € su un conto, 5 a 130 € sull'altro: 15 quote, 1650 € di costo.
        let summary = InstrumentSummary(
            instrument: instrument,
            currentPrice: price(120),
            positions: [try position(10, cost: 100_000), try position(5, cost: 65_000), AssetPosition()]
        )
        #expect(summary.quantity == 15 * AssetUnits.perUnit)
        #expect(summary.costBasisMinorUnits == 165_000)
        #expect(summary.openPositionCount == 2)
        #expect(summary.value == 180_000)
        #expect(summary.unrealized == 15_000)
        // 150 € su 1650 € di costo.
        #expect(summary.unrealizedFraction == Decimal(150) / Decimal(1650))
    }

    @Test func withoutPriceTheValueIsTheCost() throws {
        let summary = InstrumentSummary(instrument: instrument, currentPrice: nil, positions: [try position(10, cost: 100_000)])
        #expect(summary.value == 100_000)
        #expect(summary.unrealized == nil)
    }

    @Test func withoutQuantitiesThereIsNoProfit() {
        let summary = InstrumentSummary(instrument: instrument, currentPrice: price(120), positions: [])
        #expect(!summary.isOpen)
        #expect(summary.value == 0)
        #expect(summary.unrealized == nil)
        #expect(summary.instrument.shortName == "VWCE")
    }
}
