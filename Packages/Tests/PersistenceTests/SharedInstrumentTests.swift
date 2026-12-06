import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

/// Lo stesso strumento su più conti (PIANO-ANAGRAFICA-ASSET § 2.4, § 2.6).
struct SharedInstrumentTests {
    func makeFixture() async throws -> (Fixture, broker: Account, wallet: Account) {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 300_000)
        let wallet = try await fixture.addAccount("Wallet", initialBalance: 300_000)
        return (fixture, broker, wallet)
    }

    @Test func sameSymbolOnTwoAccountsSharesTheInstrumentAndThePrice() async throws {
        let (fixture, broker, wallet) = try await makeFixture()
        let first = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        // Stessi nome e simbolo, scritti in un altro modo: è lo stesso strumento.
        let second = try await fixture.addAsset("vanguard ftse all-world", symbol: "vwce", in: wallet)
        #expect(first.instrumentID == second.instrumentID)
        #expect(second.name == "Vanguard FTSE All-World", "Lo strumento c'era già: resta il suo nome")
        let other = try await fixture.addAsset("Vanguard", symbol: "VWCE", in: wallet)
        #expect(other.instrumentID != first.instrumentID, "Un altro nome: un altro strumento")

        try await fixture.database.assets.updatePrice(second.id, price: 130 * AssetUnits.perUnit, date: try #require(Day(string: "2026-12-05")))
        #expect(try await fixture.holding(first).asset.currentPrice == 130 * AssetUnits.perUnit, "Un prezzo per tutti i conti")
    }

    @Test func buyingTheSameInstrumentAgainUsesThePosition() async throws {
        let (fixture, broker, _) = try await makeFixture()
        let first = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        let again = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 5, amount: 60_000, on: "2026-12-02"))
        #expect(again.id == first.id)
        #expect(try await fixture.holding(first).position.quantity == 15 * AssetUnits.perUnit)
    }

    @Test func renamingToAnotherInstrumentsNameAndSymbolIsRejected() async throws {
        let (fixture, broker, _) = try await makeFixture()
        let etf = try await fixture.addAsset(in: broker)
        let gold = try await fixture.addAsset("Oro", symbol: "XAU", in: broker)
        await #expect(throws: InstrumentError.alreadyExists(etf.instrumentID)) {
            try await fixture.database.assets.updateAsset(
                gold.id, with: AssetDraft(name: "Vanguard FTSE All-World", symbol: "vwce", kind: .commodity)
            )
        }
    }

    @Test func tradePriceFollowsEditsAndDeletions() async throws {
        let (fixture, broker, _) = try await makeFixture()
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.buy, 10, amount: 120_000, on: "2026-12-02"), for: asset.id)
        #expect(try await fixture.holding(asset).asset.currentPrice == 120 * AssetUnits.perUnit)

        let latest = try #require(try await fixture.trades(of: asset).first).trade
        try await fixture.database.assets.updateTrade(latest.id, with: try fixture.tradeDraft(.buy, 10, amount: 110_000, on: "2026-12-02"))
        #expect(try await fixture.holding(asset).asset.currentPrice == 110 * AssetUnits.perUnit, "Il prezzo segue la modifica")

        try await fixture.database.assets.deleteTrade(latest.id)
        let holding = try await fixture.holding(asset)
        #expect(holding.asset.currentPrice == 100 * AssetUnits.perUnit, "Senza il movimento, torna il prezzo del giorno prima")
        #expect(holding.asset.currentPriceDate == Day(string: "2026-12-01"))
    }

    @Test func transferBetweenDifferentInstrumentsIsRejected() async throws {
        let (fixture, broker, wallet) = try await makeFixture()
        let etf = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        let gold = try await fixture.addAsset("Oro", symbol: "XAU", in: wallet)
        await #expect(throws: AssetTransferError.differentInstrument) {
            try await fixture.database.assets.createTransfer(
                AssetTransferDraft(quantity: AssetUnits.perUnit, date: try #require(Day(string: "2026-12-02"))),
                from: etf.id,
                to: .existing(gold.id)
            )
        }
    }

    @Test func transferToAnAccountWithThePositionUsesIt() async throws {
        let (fixture, broker, wallet) = try await makeFixture()
        let etf = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        let existing = try await fixture.addAsset(in: wallet, first: try fixture.tradeDraft(.opening, 1, amount: 9_000))
        let transfer = try await fixture.database.assets.createTransfer(
            AssetTransferDraft(quantity: 2 * AssetUnits.perUnit, date: try #require(Day(string: "2026-12-02"))),
            from: etf.id,
            to: .newAsset(in: wallet.id)
        )
        #expect(transfer.toAssetID == existing.id, "Nessuna posizione doppia")
        #expect(try await fixture.holding(existing).position.quantity == 3 * AssetUnits.perUnit)
    }
}
