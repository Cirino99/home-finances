import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

/// Trasferimenti di asset tra conti (PIANO-ASSET § 5). Come in `AssetRepositoryTests`, l'orologio è fermo:
/// i movimenti che dipendono l'uno dall'altro stanno in giorni diversi.
struct AssetTransferTests {
    /// Broker con 10 quote comprate a 100 € il 1° dicembre, e un secondo conto, Wallet.
    func makeFixture() async throws -> (Fixture, broker: Account, wallet: Account, asset: Asset) {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 200_000)
        let wallet = try await fixture.addAccount("Wallet")
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        return (fixture, broker, wallet, asset)
    }

    func draft(_ quantity: Int64, on date: String = "2026-12-02") throws -> AssetTransferDraft {
        AssetTransferDraft(quantity: quantity * AssetUnits.perUnit, date: try #require(Day(string: date)))
    }

    // MARK: Creazione

    @Test func transferToANewAssetCopiesItAndKeepsTheCost() async throws {
        let (fixture, broker, wallet, asset) = try await makeFixture()
        let transfer = try await fixture.database.assets.createTransfer(try draft(4), from: asset.id, to: .newAsset(in: wallet.id))

        let source = try await fixture.holding(asset)
        let holdings = try await fixture.holdings(of: wallet)
        let target = try #require(holdings.first)
        #expect(target.asset.id == transfer.toAssetID)
        #expect(target.asset.name == asset.name)
        #expect(target.asset.symbol == "VWCE")
        #expect(target.asset.kind == .etf)
        #expect(target.asset.currentPrice == source.asset.currentPrice, "Stesso strumento, stesso prezzo")
        #expect(target.position.quantity == 4 * AssetUnits.perUnit)
        #expect(target.position.averageCost == 100)
        #expect(source.position.quantity == 6 * AssetUnits.perUnit)
        #expect(source.position.averageCost == 100)

        #expect(try await fixture.balance(of: broker).balance == 100_000, "La liquidità non cambia")
        #expect(try await fixture.balance(of: wallet).balance == 0)
        #expect(try await fixture.balance(of: wallet).assetsValue == 40_000)
    }

    @Test func transferToAnExistingAssetMixesTheCost() async throws {
        let (fixture, _, wallet, asset) = try await makeFixture()
        let existing = try await fixture.addAsset(in: wallet, first: try fixture.tradeDraft(.opening, 10, amount: 200_000))

        try await fixture.database.assets.createTransfer(try draft(10), from: asset.id, to: .existing(existing.id))
        let target = try await fixture.holding(existing)
        #expect(target.position.quantity == 20 * AssetUnits.perUnit)
        #expect(target.position.averageCost == 150)
        #expect(!(try await fixture.holding(asset)).position.isOpen)
    }

    @Test func transferDoesNotCountInMonthlyTotals() async throws {
        let (fixture, _, wallet, asset) = try await makeFixture()
        try await fixture.database.assets.createTransfer(try draft(4), from: asset.id, to: .newAsset(in: wallet.id))
        let month = try #require(YearMonth(year: 2026, month: 12))
        let totals = try #require(try await fixture.database.operations.observeTotals(for: month).firstValue())
        #expect(totals.expense == 100_000, "Solo l'acquisto")
        #expect(totals.income == 0)
    }

    // MARK: Regole

    @Test func transferBeyondHoldingsIsRejectedAndCreatesNothing() async throws {
        let (fixture, _, wallet, asset) = try await makeFixture()
        await #expect(throws: AssetTradeError.insufficientQuantity(available: 10 * AssetUnits.perUnit)) {
            try await fixture.database.assets.createTransfer(try draft(11), from: asset.id, to: .newAsset(in: wallet.id))
        }
        await #expect(throws: AssetTradeError.insufficientQuantity(available: 0)) {
            try await fixture.database.assets.createTransfer(try draft(1, on: "2026-11-30"), from: asset.id, to: .newAsset(in: wallet.id))
        }
        #expect(try await fixture.holdings(of: wallet).isEmpty, "L'asset nuovo non resta")
    }

    @Test func sameAccountIsRejected() async throws {
        let (fixture, broker, _, asset) = try await makeFixture()
        let other = try await fixture.addAsset("Altro", symbol: "ALTRO", in: broker)
        await #expect(throws: AssetTransferError.sameAccount) {
            try await fixture.database.assets.createTransfer(try draft(1), from: asset.id, to: .newAsset(in: broker.id))
        }
        await #expect(throws: AssetTransferError.sameAccount) {
            try await fixture.database.assets.createTransfer(try draft(1), from: asset.id, to: .existing(other.id))
        }
    }

    @Test func differentCurrencyIsRejected() async throws {
        let (fixture, _, _, asset) = try await makeFixture()
        let dollars = try await fixture.addAccount("Dollari", currency: "USD")
        await #expect(throws: AssetTransferError.currencyMismatch) {
            try await fixture.database.assets.createTransfer(try draft(1), from: asset.id, to: .newAsset(in: dollars.id))
        }
    }

    @Test func archivedDestinationIsRejected() async throws {
        let (fixture, _, wallet, asset) = try await makeFixture()
        let archived = try await fixture.addAsset(in: wallet)
        try await fixture.database.assets.setArchived(archived.id, isArchived: true)
        await #expect(throws: AssetTradeError.assetArchived) {
            try await fixture.database.assets.createTransfer(try draft(1), from: asset.id, to: .existing(archived.id))
        }
    }

    // MARK: Storia

    @Test func receivedQuotesCanBeSoldButTheTransferCannotThenBeRemoved() async throws {
        let (fixture, _, wallet, asset) = try await makeFixture()
        let transfer = try await fixture.database.assets.createTransfer(try draft(4), from: asset.id, to: .newAsset(in: wallet.id))
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.sell, 3, amount: 45_000, on: "2026-12-03"), for: transfer.toAssetID)

        let target = try #require(try await fixture.holdings(of: wallet).first)
        #expect(target.position.realizedMinorUnits == 15_000, "(150 − 100) × 3")

        await #expect(throws: AssetTradeError.insufficientQuantity(available: 0)) {
            try await fixture.database.assets.deleteTransfer(transfer.id)
        }
        await #expect(throws: AssetTradeError.insufficientQuantity(available: 2 * AssetUnits.perUnit)) {
            try await fixture.database.assets.updateTransfer(transfer.id, with: try draft(2))
        }
        // Spostarlo dopo la vendita la lascerebbe scoperta.
        await #expect(throws: AssetTradeError.insufficientQuantity(available: 0)) {
            try await fixture.database.assets.updateTransfer(transfer.id, with: try draft(4, on: "2026-12-04"))
        }
    }

    @Test func sourceCannotLoseTheQuotesItTransferred() async throws {
        let (fixture, _, wallet, asset) = try await makeFixture()
        try await fixture.database.assets.createTransfer(try draft(10), from: asset.id, to: .newAsset(in: wallet.id))
        let buy = try #require(try await fixture.trades(of: asset).first).trade

        await #expect(throws: AssetTradeError.insufficientQuantity(available: 5 * AssetUnits.perUnit)) {
            try await fixture.database.assets.updateTrade(buy.id, with: try fixture.tradeDraft(.buy, 5, amount: 50_000))
        }
        await #expect(throws: AssetTradeError.insufficientQuantity(available: 0)) {
            try await fixture.database.assets.deleteTrade(buy.id)
        }
    }

    @Test func editingAnEarlierBuyMovesTheDestinationCost() async throws {
        let (fixture, _, wallet, asset) = try await makeFixture()
        let transfer = try await fixture.database.assets.createTransfer(try draft(5), from: asset.id, to: .newAsset(in: wallet.id))
        let buy = try #require(try await fixture.trades(of: asset).first).trade

        try await fixture.database.assets.updateTrade(buy.id, with: try fixture.tradeDraft(.buy, 10, amount: 120_000))
        let target = try #require(try await fixture.database.assets.observeHolding(transfer.toAssetID).firstValue() ?? nil)
        #expect(target.position.averageCost == 120, "Il costo non è salvato: segue l'acquisto")
    }

    @Test func updatingAndDeletingATransfer() async throws {
        let (fixture, _, wallet, asset) = try await makeFixture()
        let transfer = try await fixture.database.assets.createTransfer(try draft(4), from: asset.id, to: .newAsset(in: wallet.id))

        let updated = try await fixture.database.assets.updateTransfer(transfer.id, with: AssetTransferDraft(
            quantity: 6 * AssetUnits.perUnit, date: try #require(Day(string: "2026-12-05")), note: "  verso il wallet "
        ))
        #expect(updated.createdAt == transfer.createdAt)
        #expect(updated.note == "verso il wallet")
        #expect(try await fixture.holding(asset).position.quantity == 4 * AssetUnits.perUnit)

        try await fixture.database.assets.deleteTransfer(transfer.id)
        #expect(try await fixture.holding(asset).position.quantity == 10 * AssetUnits.perUnit)
        await #expect(throws: RepositoryError.notFound) {
            try await fixture.database.assets.deleteTransfer(transfer.id)
        }
    }

    // MARK: Lettura e archiviazione

    @Test func transfersAreReadFromBothAssets() async throws {
        let (fixture, _, wallet, asset) = try await makeFixture()
        let transfer = try await fixture.database.assets.createTransfer(try draft(4), from: asset.id, to: .newAsset(in: wallet.id))

        let fromSource = try #require(try await fixture.database.assets.observeTransfers(asset: asset.id).firstValue())
        let fromTarget = try #require(try await fixture.database.assets.observeTransfers(asset: transfer.toAssetID).firstValue())
        #expect(fromSource.map(\.id) == [transfer.id])
        #expect(fromTarget.map(\.id) == [transfer.id])

        let item = try #require(try await fixture.database.assets.observeTransfer(transfer.id).firstValue() ?? nil)
        #expect(item.fromAsset.id == asset.id)
        #expect(item.toAsset.accountID == wallet.id)
        #expect(item.accountsTitle == "Broker → Wallet")
    }

    @Test func assetsWithTransfersAreArchivedNotDeleted() async throws {
        let (fixture, _, wallet, asset) = try await makeFixture()
        let transfer = try await fixture.database.assets.createTransfer(try draft(10), from: asset.id, to: .newAsset(in: wallet.id))
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.sell, 10, amount: 110_000, on: "2026-12-03"), for: transfer.toAssetID)
        #expect(try await fixture.database.assets.remove(transfer.toAssetID) == .archived)
    }

    @Test func databaseRejectsTransferToItself() async throws {
        let (fixture, _, _, asset) = try await makeFixture()
        #expect(throws: DatabaseError.self) {
            try fixture.execute(
                """
                INSERT INTO asset_transfer (id, from_asset_id, to_asset_id, quantity, date, created_at, updated_at)
                VALUES (?, ?, ?, 1, '2026-12-02', '2026-12-02T00:00:00.000Z', '2026-12-02T00:00:00.000Z')
                """,
                arguments: [UUID().uuidString, asset.id.databaseValue, asset.id.databaseValue]
            )
        }
    }
}

/// Trasferimenti di asset nell'elenco dei movimenti (PIANO-ASSET § 5.3).
struct AssetTransferMovementListTests {
    @Test func transfersAreInvestmentMovementsOfBothAccounts() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 200_000)
        let wallet = try await fixture.addAccount("Wallet")
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        let transfer = try await fixture.database.assets.createTransfer(
            AssetTransferDraft(quantity: 4 * AssetUnits.perUnit, date: try #require(Day(string: "2026-12-02")), note: "verso il wallet"),
            from: asset.id,
            to: .newAsset(in: wallet.id)
        )

        let all = try await fixture.movements()
        #expect(all.map(\.id) == [.assetTransfer(transfer.id), all[1].id], "Il trasferimento, poi l'acquisto")
        guard case .assetTransfer(let item) = all.first else {
            Issue.record("Il primo movimento è il trasferimento")
            return
        }
        #expect(item.fromAsset.id == asset.id)
        #expect(item.toAsset.accountID == wallet.id)
        #expect(item.accountsTitle == "Broker → Wallet")
        #expect(item.transfer.quantity == 4 * AssetUnits.perUnit)

        #expect(try await fixture.movements(MovementQuery(kind: .investment)).count == 2)
        #expect(try await fixture.movements(MovementQuery(kind: .transfer)).isEmpty, "Non è un trasferimento di liquidità")
        #expect(try await fixture.movements(MovementQuery(accountID: wallet.id)).map(\.id) == [.assetTransfer(transfer.id)])
        #expect(try await fixture.movements(MovementQuery(accountID: broker.id)).count == 2)
        #expect(try await fixture.movements(MovementQuery(searchText: "wallet")).count == 1)
        #expect(try await fixture.movements(MovementQuery(searchText: "VWCE")).count == 2)
        let month = try #require(YearMonth(year: 2026, month: 12))
        #expect(try await fixture.movements(MovementQuery(period: .month(month))).count == 2)
    }
}
