import Core
import Foundation
import Persistence
import Testing
@testable import OperationEditorFeature

@MainActor
struct AssetTransferEditorModelTests {
    let database: AppDatabase
    let today: Date
    let calendar: Calendar
    let broker: Account
    let asset: Asset

    init() async throws {
        database = try AppDatabase.inMemory()
        try await database.seedIfNeeded(currency: "EUR")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        self.calendar = calendar
        today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12)))
        broker = try await database.accounts.create(name: "Broker", currency: "EUR", initialBalance: 100_000)
        // 10 quote a 100 € il 1° dicembre.
        asset = try await database.assets.createAsset(
            AssetDraft(name: "Vanguard FTSE All-World", symbol: "VWCE", kind: .etf),
            in: broker.id,
            firstTrade: AssetTradeDraft(
                kind: .buy, quantity: 10 * AssetUnits.perUnit, amount: 100_000, date: try #require(Day(string: "2026-12-01"))
            )
        )
    }

    func makeModel() async -> AssetTransferEditorModel {
        let model = AssetTransferEditorModel(
            from: asset.id, assets: database.assets, movements: database.movements, now: today, calendar: calendar
        )
        await model.load()
        return model
    }

    @Test func withoutAnotherAccountThereIsNowhereToGo() async {
        let model = await makeModel()
        #expect(model.loadState == .ready)
        #expect(model.targetAccounts.map(\.name) == [DefaultData.accountName], "Il conto iniziale è un altro conto")
        try? await database.accounts.setArchived(model.targetAccounts[0].id, isArchived: true)

        let again = await makeModel()
        #expect(again.hasNoTargetAccount)
        #expect(!again.canSave)
    }

    @Test func defaultsMoveEverythingToANewCopy() async throws {
        let wallet = try await database.accounts.create(name: "Wallet", currency: "EUR", initialBalance: 0)
        try await database.accounts.create(name: "Dollari", currency: "USD", initialBalance: 0)
        let model = await makeModel()

        #expect(!model.targetAccounts.contains { $0.currency == "USD" }, "Solo la stessa valuta")
        #expect(!model.targetAccounts.contains { $0.id == broker.id }, "Non lo stesso conto")
        model.targetAccountID = wallet.id
        #expect(model.destination == .new)
        #expect(model.quantity == 10 * AssetUnits.perUnit, "Di default tutte le quote")
        #expect(model.averageCost == 100)
        #expect(model.canSave)
        #expect(await model.save())

        let holdings = try await database.assets.observeHoldings(account: wallet.id, includingArchived: false).currentValue()
        #expect(holdings.first?.asset.symbol == "VWCE")
        #expect(holdings.first?.position.averageCost == 100)
    }

    @Test func suggestsTheSameSymbolInTheTargetAccount() async throws {
        let wallet = try await database.accounts.create(name: "Wallet", currency: "EUR", initialBalance: 0)
        try await database.assets.createAsset(AssetDraft(name: "Altro", symbol: "ALTRO", kind: .stock), in: wallet.id, firstTrade: nil)
        let same = try await database.assets.createAsset(AssetDraft(name: "vanguard ftse all-world", symbol: "vwce", kind: .etf), in: wallet.id, firstTrade: nil)

        let model = await makeModel()
        model.targetAccountID = wallet.id
        #expect(model.destination == .existing(same.id))
        #expect(model.targetAssets.map(\.asset.id) == [same.id], "Solo lo stesso strumento")
    }

    @Test func quantityBeyondHoldingsCannotBeSaved() async throws {
        let wallet = try await database.accounts.create(name: "Wallet", currency: "EUR", initialBalance: 0)
        let model = await makeModel()
        model.targetAccountID = wallet.id
        model.quantityText = "10,5"
        #expect(model.exceedsQuantity)
        #expect(!model.canSave)
        model.quantityText = "2,5"
        #expect(model.canSave)
    }

    @Test func transferBeforeThePurchaseIsRejected() async throws {
        let wallet = try await database.accounts.create(name: "Wallet", currency: "EUR", initialBalance: 0)
        let model = await makeModel()
        model.targetAccountID = wallet.id
        model.date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 12)))
        #expect(!(await model.save()))
        #expect(model.saveError == .insufficientQuantity(available: 0))
    }

    @Test func editingKeepsTheAssetsAndChangesTheQuantity() async throws {
        let wallet = try await database.accounts.create(name: "Wallet", currency: "EUR", initialBalance: 0)
        let transfer = try await database.assets.createTransfer(
            AssetTransferDraft(quantity: 4 * AssetUnits.perUnit, date: try #require(Day(string: "2026-12-02"))),
            from: asset.id,
            to: .newAsset(in: wallet.id)
        )
        let model = AssetTransferEditorModel(
            transferID: transfer.id, assets: database.assets, movements: database.movements, now: today, calendar: calendar
        )
        await model.load()

        #expect(model.isEditing)
        #expect(model.fixedTarget?.id == transfer.toAssetID)
        #expect(model.fixedTargetAccountName == "Wallet")
        #expect(model.availableQuantity == 10 * AssetUnits.perUnit, "Le quote del trasferimento tornano disponibili")
        #expect(!model.hasChanges)

        model.quantityText = "6"
        #expect(model.canSave)
        #expect(await model.save())
        let target = try #require(try await database.assets.observeHolding(transfer.toAssetID).currentValue())
        #expect(target.position.quantity == 6 * AssetUnits.perUnit)
    }

    @Test func assetTransferRequests() {
        #expect(EditorRequest.newAssetTransfer(from: AssetID()).isAsset)
        #expect(EditorRequest.editAssetTransfer(AssetTransferID()).isAsset)
        #expect(!EditorRequest.editAssetTransfer(AssetTransferID()).isTransfer, "Non è un trasferimento di liquidità")
    }
}
