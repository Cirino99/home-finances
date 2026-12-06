import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

/// Anagrafica degli strumenti e storico dei prezzi (PIANO-ANAGRAFICA-ASSET § 2.4, § 2.5, § 2.7).
/// Come negli altri test degli asset, l'orologio è fermo: i movimenti stanno in giorni diversi.
struct InstrumentRepositoryTests {
    func day(_ string: String) throws -> Day {
        try #require(Day(string: string))
    }

    func summaries(_ fixture: Fixture, includingArchived: Bool = true) async throws -> [InstrumentSummary] {
        try #require(try await fixture.database.instruments.observeInstruments(includingArchived: includingArchived).firstValue())
    }

    func summary(_ fixture: Fixture, _ id: InstrumentID) async throws -> InstrumentSummary {
        try #require(try await fixture.database.instruments.observeInstrument(id).firstValue() ?? nil)
    }

    // MARK: Strumenti

    @Test func createdInstrumentHasTheAppCurrencyAndNoPositions() async throws {
        let fixture = try await Fixture()
        let instrument = try await fixture.database.instruments.createInstrument(
            InstrumentDraft(name: "  Bitcoin ", symbol: " btc ", kind: .crypto)
        )
        #expect(instrument.name == "Bitcoin")
        #expect(instrument.symbol == "BTC")
        #expect(instrument.currency == "EUR")

        let summary = try await summary(fixture, instrument.id)
        #expect(!summary.isOpen)
        #expect(summary.currentPrice == nil)
        #expect(try await fixture.database.instruments.observePositions(instrument.id).firstValue() == [])
    }

    @Test func symbolIsUniqueIgnoringCase() async throws {
        let fixture = try await Fixture()
        let bitcoin = try await fixture.database.instruments.createInstrument(InstrumentDraft(name: "Bitcoin", symbol: "BTC", kind: .crypto))
        await #expect(throws: InstrumentError.symbolInUse(bitcoin.id)) {
            try await fixture.database.instruments.createInstrument(InstrumentDraft(name: "Altro", symbol: "btc", kind: .crypto))
        }
        let ether = try await fixture.database.instruments.createInstrument(InstrumentDraft(name: "Ether", symbol: "ETH", kind: .crypto))
        await #expect(throws: InstrumentError.symbolInUse(bitcoin.id)) {
            try await fixture.database.instruments.updateInstrument(ether.id, with: InstrumentDraft(name: "Ether", symbol: "Btc", kind: .crypto))
        }
        // Lo stesso strumento può tenere il suo simbolo.
        try await fixture.database.instruments.updateInstrument(bitcoin.id, with: InstrumentDraft(name: "Bitcoin", symbol: "BTC", kind: .crypto))
    }

    @Test func renamingChangesEveryAccount() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 300_000)
        let wallet = try await fixture.addAccount("Wallet", initialBalance: 300_000)
        let first = try await fixture.addAsset(in: broker)
        let second = try await fixture.addAsset(in: wallet)

        try await fixture.database.instruments.updateInstrument(
            first.instrumentID, with: InstrumentDraft(name: "All-World", symbol: "VWCE", kind: .etf)
        )
        #expect(try await fixture.holding(first).asset.name == "All-World")
        #expect(try await fixture.holding(second).asset.name == "All-World")
    }

    @Test func unusedInstrumentIsDeletedWithItsPricesUsedOneIsArchived() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 300_000)
        let unused = try await fixture.database.instruments.createInstrument(InstrumentDraft(name: "Oro", kind: .commodity))
        try await fixture.database.instruments.setPrice(unused.id, price: AssetUnits.perUnit, date: try day("2026-12-01"))
        let used = try await fixture.addAsset(in: broker)

        #expect(try await fixture.database.instruments.removeInstrument(unused.id) == .deleted)
        let prices = try fixture.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM instrument_price") }
        #expect(prices == 0, "I prezzi se ne vanno con lo strumento")

        #expect(try await fixture.database.instruments.removeInstrument(used.instrumentID) == .archived)
        #expect(try await summaries(fixture, includingArchived: false).isEmpty)
        #expect(try await summaries(fixture).count == 1)
    }

    @Test func archivedInstrumentCannotBeChosenForANewAsset() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 300_000)
        let instrument = try await fixture.database.instruments.createInstrument(InstrumentDraft(name: "Oro", symbol: "XAU", kind: .commodity))
        try await fixture.database.instruments.setArchived(instrument.id, isArchived: true)
        await #expect(throws: InstrumentError.archived) {
            try await fixture.addAsset("Oro", symbol: "XAU", in: broker)
        }
    }

    // MARK: Prezzi

    @Test func manualPriceCanBeRemovedAndTheTradePriceComesBack() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 300_000)
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        let instruments = fixture.database.instruments

        try await instruments.setPrice(asset.instrumentID, price: 105 * AssetUnits.perUnit, date: try day("2026-12-01"))
        #expect(try await summary(fixture, asset.instrumentID).currentPrice?.price == 105 * AssetUnits.perUnit)

        try await instruments.deleteManualPrice(asset.instrumentID, date: try day("2026-12-01"))
        let price = try #require(try await summary(fixture, asset.instrumentID).currentPrice)
        #expect(price.price == 100 * AssetUnits.perUnit, "Torna il prezzo dell'acquisto")
        #expect(price.source == .trade)

        await #expect(throws: RepositoryError.notFound, "Un prezzo che viene da un movimento non si toglie") {
            try await instruments.deleteManualPrice(asset.instrumentID, date: try day("2026-12-01"))
        }
        await #expect(throws: AssetDraftError.priceNegative) {
            try await instruments.setPrice(asset.instrumentID, price: -1, date: try day("2026-12-02"))
        }
        await #expect(throws: RepositoryError.notFound) {
            try await instruments.setPrice(InstrumentID(), price: 1, date: try day("2026-12-02"))
        }
    }

    @Test func pricesAreNewestFirst() async throws {
        let fixture = try await Fixture()
        let instrument = try await fixture.database.instruments.createInstrument(InstrumentDraft(name: "Oro", kind: .commodity))
        for (date, price) in [("2026-12-02", 2), ("2026-12-05", 5), ("2026-12-01", 1)] as [(String, Int64)] {
            try await fixture.database.instruments.setPrice(instrument.id, price: price, date: try day(date))
        }
        let prices = try #require(try await fixture.database.instruments.observePrices(instrument.id).firstValue())
        #expect(prices.map(\.price) == [5, 2, 1])
        #expect(prices.allSatisfy { $0.source == .manual })
    }

    // MARK: Anagrafica

    @Test func summaryAddsUpEveryAccount() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 300_000)
        let wallet = try await fixture.addAccount("Wallet", initialBalance: 300_000)
        // 10 a 100 € sul broker, 5 a 130 € sul wallet; poi 2 quote passano dal broker al wallet.
        let first = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        try await fixture.addAsset(in: wallet, first: try fixture.tradeDraft(.buy, 5, amount: 65_000, on: "2026-12-02"))
        try await fixture.database.assets.createTransfer(
            AssetTransferDraft(quantity: 2 * AssetUnits.perUnit, date: try day("2026-12-03")),
            from: first.id,
            to: .newAsset(in: wallet.id)
        )
        try await fixture.addAsset("Oro", symbol: nil, in: broker)

        let all = try await summaries(fixture)
        #expect(all.map(\.instrument.name) == ["Oro", "Vanguard FTSE All-World"], "In ordine di nome")
        let etf = try #require(all.last)
        #expect(etf.quantity == 15 * AssetUnits.perUnit, "Il trasferimento non cambia il totale")
        #expect(etf.costBasisMinorUnits == 165_000)
        #expect(etf.openPositionCount == 2)
        #expect(etf.currentPrice?.price == 130 * AssetUnits.perUnit, "L'acquisto più recente")
        #expect(etf.value == 195_000)

        let positions = try #require(try await fixture.database.instruments.observePositions(first.instrumentID).firstValue())
        #expect(positions.map(\.accountName) == ["Broker", "Wallet"])
        #expect(positions.map(\.position.quantity) == [8 * AssetUnits.perUnit, 7 * AssetUnits.perUnit])
    }
}
