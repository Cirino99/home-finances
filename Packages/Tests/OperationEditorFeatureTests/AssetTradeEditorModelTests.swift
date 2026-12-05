import Core
import Foundation
import Persistence
import Testing
@testable import OperationEditorFeature

@MainActor
struct AssetTradeEditorModelTests {
    let database: AppDatabase
    let today: Date
    let calendar: Calendar
    let broker: Account

    init() async throws {
        database = try AppDatabase.inMemory()
        try await database.seedIfNeeded(currency: "EUR")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        self.calendar = calendar
        today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12)))
        broker = try await database.accounts.create(name: "Broker", currency: "EUR", initialBalance: 100_000)
    }

    func makeModel(_ kind: AssetTradeKind, asset: AssetID? = nil) async -> AssetTradeEditorModel {
        let model = AssetTradeEditorModel(
            kind: kind, account: broker.id, asset: asset, assets: database.assets, movements: database.movements,
            now: today, calendar: calendar
        )
        await model.load()
        return model
    }

    func editModel(_ id: AssetTradeID) async -> AssetTradeEditorModel {
        let model = AssetTradeEditorModel(
            tradeID: id, assets: database.assets, movements: database.movements, now: today, calendar: calendar
        )
        await model.load()
        return model
    }

    /// Asset con un acquisto di 10 quote a 100 € il 1° dicembre.
    func addAsset() async throws -> Asset {
        try await database.assets.createAsset(
            AssetDraft(name: "Vanguard FTSE All-World", symbol: "VWCE", kind: .etf),
            in: broker.id,
            firstTrade: AssetTradeDraft(
                kind: .buy, quantity: 10 * AssetUnits.perUnit, amount: 100_000 / 2, date: try #require(Day(string: "2026-12-01"))
            )
        )
    }

    func holdings() async throws -> [AssetHolding] {
        try await database.assets.observeHoldings(account: broker.id, includingArchived: true).currentValue()
    }

    // MARK: Richieste

    @Test func assetRequests() {
        let requests: [EditorRequest] = [
            .newTrade(kind: .buy, account: AccountID(), asset: nil), .editTrade(AssetTradeID()),
            .editAsset(AssetID()), .updatePrice(AssetID()),
        ]
        for request in requests {
            #expect(request.isAsset)
            #expect(!request.isTransfer)
        }
        #expect(!EditorRequest.new(kind: nil).isAsset)
    }

    // MARK: Acquisto

    @Test func buyingANewAssetWithoutAnyStartsFromNew() async throws {
        let model = await makeModel(.buy)
        #expect(model.loadState == .ready)
        #expect(model.assetChoice == .new)
        #expect(model.canCreateAsset)
        #expect(model.availableLiquidity == 100_000)
        #expect(!model.canSave, "Mancano nome, quantità e prezzo")

        model.newAssetName = "Bitcoin"
        model.newAssetSymbol = "btc"
        model.newAssetKind = .crypto
        model.quantityText = "0,015"
        model.priceText = "50000"
        // 0,015 × 50.000 = 750,00 €, entro i 1.000 € del conto.
        #expect(model.totalText == AmountInput.text(minorUnits: 75_000))
        #expect(model.canSave)
        #expect(await model.save())

        let holding = try #require(try await holdings().first)
        #expect(holding.asset.symbol == "BTC")
        #expect(holding.position.quantity == 1_500_000)
        #expect(holding.position.costBasisMinorUnits == 75_000)
    }

    @Test func totalWrittenByHandIsKept() async throws {
        let model = await makeModel(.buy)
        model.newAssetName = "ETF"
        model.quantityText = "3"
        model.priceText = "33,33"
        #expect(model.total == 9_999)

        model.setTotal("100,01")
        model.priceText = "40"
        #expect(model.total == 10_001, "Il totale del broker non si ricalcola")
        #expect(model.isTotalEdited)

        model.recalculateTotalFromPrice()
        #expect(model.total == 12_000)
        #expect(!model.isTotalEdited)
    }

    @Test func buyBeyondLiquidityCannotBeSaved() async throws {
        let model = await makeModel(.buy)
        model.newAssetName = "ETF"
        model.quantityText = "1"
        model.priceText = "1000,01"
        #expect(model.exceedsLiquidity)
        #expect(!model.canSave)

        model.priceText = "1000"
        #expect(!model.exceedsLiquidity)
        #expect(model.canSave)
    }

    @Test func buyingAnExistingAssetPrefillsItsPrice() async throws {
        let asset = try await addAsset()
        let model = await makeModel(.buy, asset: asset.id)
        #expect(model.assetChoice == .existing(asset.id))
        #expect(model.priceText == AssetUnitsInput.text(units: 50 * AssetUnits.perUnit))
        #expect(model.availableLiquidity == 50_000)

        model.quantityText = "2"
        #expect(await model.save())
        #expect(try await holdings().first?.position.quantity == 12 * AssetUnits.perUnit)
    }

    // MARK: Vendita

    @Test func sellingOffersOnlyOwnedAssetsAndLimitsQuantity() async throws {
        let asset = try await addAsset()
        try await database.assets.createAsset(AssetDraft(name: "Vuoto", kind: .stock), in: broker.id, firstTrade: nil)

        let model = await makeModel(.sell)
        #expect(!model.canCreateAsset)
        #expect(model.selectableAssets.map(\.asset.id) == [asset.id])
        #expect(model.assetChoice == .existing(asset.id))
        #expect(model.availableQuantity == 10 * AssetUnits.perUnit)

        model.quantityText = "11"
        #expect(model.exceedsQuantity)
        #expect(!model.canSave)

        model.quantityText = "4"
        model.priceText = "60"
        #expect(await model.save())
        let holding = try #require(try await holdings().first { $0.asset.id == asset.id })
        #expect(holding.position.quantity == 6 * AssetUnits.perUnit)
    }

    @Test func sellingWithoutAssetsShowsNothingToSell() async {
        let model = await makeModel(.sell)
        #expect(model.loadState == .ready)
        #expect(model.assetChoice == nil)
    }

    @Test func saleBeforeThePurchaseIsRejectedByTheRepository() async throws {
        _ = try await addAsset()
        let model = await makeModel(.sell)
        model.quantityText = "1"
        model.priceText = "50"
        model.date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 12)))
        #expect(model.canSave, "Oggi le quote ci sono")
        #expect(!(await model.save()))
        #expect(model.saveError == .insufficientQuantity(available: 0))
    }

    // MARK: Asset già posseduto

    @Test func ownedAssetDoesNotUseLiquidity() async throws {
        let model = await makeModel(.opening)
        #expect(model.assetChoice == .new)
        model.newAssetName = "Oro fisico"
        model.newAssetKind = .commodity
        model.quantityText = "2"
        model.priceText = "2000"
        #expect(!model.exceedsLiquidity, "Oltre la liquidità, ma non la usa")
        #expect(await model.save())

        let balance = try #require(try await database.movements.observeBalances().currentValue().first { $0.account.id == broker.id })
        #expect(balance.balance == 100_000)
        #expect(balance.assetsValue == 400_000)
    }

    // MARK: Modifica

    @Test func editingKeepsKindAssetAndAmount() async throws {
        let asset = try await addAsset()
        let trade = try #require(try await database.assets.observeTrades(asset: asset.id).currentValue().first).trade
        let model = await editModel(trade.id)

        #expect(model.isEditing)
        #expect(model.kind == .buy)
        #expect(model.assetChoice == .existing(asset.id))
        #expect(!model.canCreateAsset)
        #expect(model.quantity == 10 * AssetUnits.perUnit)
        #expect(model.total == 50_000)
        #expect(model.availableLiquidity == 100_000, "L'acquisto stesso torna disponibile")
        #expect(!model.hasChanges)

        model.quantityText = "11"
        model.priceText = "50"
        #expect(model.hasChanges)
        #expect(await model.save())
        #expect(try await holdings().first?.position.quantity == 11 * AssetUnits.perUnit)
    }

    @Test func missingTradeFailsToLoad() async {
        let model = await editModel(AssetTradeID())
        #expect(model.loadState == .failed)
    }
}

@MainActor
struct AssetEditorModelTests {
    @Test func editsNameAndUpdatesPrice() async throws {
        let database = try AppDatabase.inMemory()
        try await database.seedIfNeeded(currency: "EUR")
        let account = try #require(try await database.accounts.observeAccounts(includingArchived: false).currentValue().first)
        let asset = try await database.assets.createAsset(
            AssetDraft(name: "Oro", kind: .commodity), in: account.id,
            firstTrade: AssetTradeDraft(kind: .opening, quantity: 2 * AssetUnits.perUnit, amount: 400_000, date: try #require(Day(string: "2026-12-01")))
        )

        let editor = AssetEditorModel(assetID: asset.id, assets: database.assets)
        await editor.load()
        #expect(editor.name == "Oro")
        #expect(!editor.hasChanges)
        editor.symbol = "xau"
        #expect(editor.hasChanges)
        #expect(await editor.save())

        let price = AssetPriceModel(assetID: asset.id, assets: database.assets)
        await price.load()
        #expect(price.priceText.isEmpty, "Mai inserito")
        price.priceText = "2100,5"
        #expect(price.previewValue == 420_100)
        #expect(await price.save())

        let holding = try #require(try await database.assets.observeHolding(asset.id).currentValue())
        #expect(holding.asset.symbol == "XAU")
        #expect(holding.asset.currentPrice == 210_050_000_000)
        #expect(holding.value == 420_100)
    }
}
