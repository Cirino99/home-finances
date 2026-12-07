import Core
import Foundation
import Persistence
import Testing
@testable import OperationEditorFeature

/// Editor dello strumento e del suo prezzo (PIANO-ANAGRAFICA-ASSET § 2.5, § 2.6).
@MainActor
struct InstrumentEditorModelTests {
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

    @Test func instrumentRequests() {
        for request in [EditorRequest.newInstrument, .editInstrument(InstrumentID()), .updateInstrumentPrice(InstrumentID())] {
            #expect(request.isAsset)
            #expect(!request.isTransfer)
        }
    }

    @Test func newInstrument() async throws {
        let model = InstrumentEditorModel(instrumentID: nil, instruments: database.instruments)
        await model.load()
        #expect(model.loadState == .ready)
        #expect(!model.isEditing)
        #expect(!model.canSave, "Manca il nome")
        #expect(!model.hasChanges)

        model.name = "Bitcoin"
        model.symbol = "btc"
        model.kind = .crypto
        #expect(model.hasChanges)
        #expect(await model.save())
        #expect(model.created?.symbol == "BTC")
        #expect(model.created?.currency == "EUR")
    }

    @Test func sameNameAndSymbolIsRejected() async throws {
        try await database.instruments.createInstrument(InstrumentDraft(name: "Bitcoin", symbol: "BTC", kind: .crypto))
        let model = InstrumentEditorModel(instrumentID: nil, instruments: database.instruments)
        await model.load()
        model.name = "bitcoin"
        #expect(!model.canSave, "Manca il simbolo")
        model.symbol = "btc"
        #expect(model.canSave)
        #expect(!(await model.save()))
        #expect(model.saveError == .alreadyExists)
    }

    @Test func editingChangesTheInstrumentOfEveryAccount() async throws {
        let wallet = try await database.accounts.create(name: "Wallet", currency: "EUR", initialBalance: 0)
        let first = try await database.assets.createAsset(
            AssetDraft(name: "Vanguard FTSE All-World", symbol: "VWCE", kind: .etf), in: broker.id, firstTrade: nil
        )
        let second = try await database.assets.createAsset(
            AssetDraft(name: "Vanguard FTSE All-World", symbol: "VWCE", kind: .etf), in: wallet.id, firstTrade: nil
        )

        let model = InstrumentEditorModel(instrumentID: first.instrumentID, instruments: database.instruments)
        await model.load()
        #expect(model.isEditing)
        #expect(model.name == "Vanguard FTSE All-World")
        #expect(model.symbol == "VWCE")
        model.name = "All-World"
        #expect(await model.save())

        let holding = try await database.assets.observeHolding(second.id).currentValue()
        #expect(holding?.asset.name == "All-World")
    }

    @Test func priceIsSharedAndPreviewsTheValueOfAllAccounts() async throws {
        let wallet = try await database.accounts.create(name: "Wallet", currency: "EUR", initialBalance: 100_000)
        let day = try #require(Day(string: "2026-12-01"))
        let first = try await database.assets.createAsset(
            AssetDraft(name: "Vanguard FTSE All-World", symbol: "VWCE", kind: .etf),
            in: broker.id,
            firstTrade: AssetTradeDraft(kind: .buy, quantity: 10 * AssetUnits.perUnit, amount: 100_000, date: day)
        )
        try await database.assets.createAsset(
            AssetDraft(name: "Vanguard FTSE All-World", symbol: "VWCE", kind: .etf),
            in: wallet.id,
            firstTrade: AssetTradeDraft(kind: .opening, quantity: 5 * AssetUnits.perUnit, amount: 50_000, date: day)
        )

        let model = InstrumentPriceModel(instrumentID: first.instrumentID, instruments: database.instruments, now: today, calendar: calendar)
        await model.load()
        #expect(model.loadState == .ready)
        #expect(model.priceText == AssetUnitsInput.text(units: 100 * AssetUnits.perUnit), "Il prezzo dell'acquisto")
        #expect(!model.hasChanges)

        model.priceText = AssetUnitsInput.text(units: 120 * AssetUnits.perUnit)
        #expect(model.previewValue == 180_000, "15 quote su tutti i conti × 120 €")
        #expect(await model.save())

        let summary = try await database.instruments.observeInstrument(first.instrumentID).currentValue()
        #expect(summary?.currentPrice?.price == 120 * AssetUnits.perUnit)
        #expect(summary?.currentPrice?.date == Day(string: "2026-12-05"), "La data di oggi")
        #expect(summary?.currentPrice?.source == .manual)
    }

    @Test func missingInstrumentFailsToLoad() async throws {
        let editor = InstrumentEditorModel(instrumentID: InstrumentID(), instruments: database.instruments)
        await editor.load()
        #expect(editor.loadState == .failed)
        let price = InstrumentPriceModel(instrumentID: InstrumentID(), instruments: database.instruments)
        await price.load()
        #expect(price.loadState == .failed)
    }
}

/// La scelta dello strumento nell'acquisto (PIANO-ANAGRAFICA-ASSET § 2.6).
@MainActor
struct AssetTradeInstrumentChoiceTests {
    let database: AppDatabase
    let broker: Account
    let wallet: Account
    let day: Day

    init() async throws {
        database = try AppDatabase.inMemory()
        try await database.seedIfNeeded(currency: "EUR")
        broker = try await database.accounts.create(name: "Broker", currency: "EUR", initialBalance: 100_000)
        wallet = try await database.accounts.create(name: "Wallet", currency: "EUR", initialBalance: 100_000)
        day = try #require(Day(string: "2026-12-01"))
    }

    func makeModel(_ kind: AssetTradeKind, in account: Account) async -> AssetTradeEditorModel {
        let model = AssetTradeEditorModel(
            kind: kind, account: account.id, assets: database.assets, instruments: database.instruments,
            movements: database.movements
        )
        await model.load()
        return model
    }

    @Test func instrumentsOfOtherAccountsCanBeBoughtWithTheirPrice() async throws {
        let owned = try await database.assets.createAsset(
            AssetDraft(name: "Vanguard FTSE All-World", symbol: "VWCE", kind: .etf),
            in: broker.id,
            firstTrade: AssetTradeDraft(kind: .buy, quantity: 10 * AssetUnits.perUnit, amount: 100_000, date: day)
        )
        try await database.instruments.createInstrument(InstrumentDraft(name: "Oro", symbol: "XAU", kind: .commodity))

        let model = await makeModel(.buy, in: wallet)
        #expect(model.selectableAssets.isEmpty)
        #expect(model.otherInstruments.map(\.name) == ["Oro", "Vanguard FTSE All-World"])

        model.assetChoice = .instrument(owned.instrumentID)
        #expect(model.priceText == AssetUnitsInput.text(units: 100 * AssetUnits.perUnit), "Il prezzo dello strumento")
        model.quantityText = "2"
        #expect(await model.save())

        let holdings = try await database.assets.observeHoldings(account: wallet.id, includingArchived: true).currentValue()
        #expect(holdings.map(\.asset.instrumentID) == [owned.instrumentID])
        #expect(holdings.first?.position.quantity == 2 * AssetUnits.perUnit)
    }

    @Test func ownedInstrumentsAreNotOfferedAgain() async throws {
        try await database.assets.createAsset(
            AssetDraft(name: "Vanguard FTSE All-World", symbol: "VWCE", kind: .etf), in: broker.id, firstTrade: nil
        )
        let model = await makeModel(.buy, in: broker)
        #expect(model.selectableAssets.count == 1)
        #expect(model.otherInstruments.isEmpty, "Lo strumento c'è già nel conto")
    }

    @Test func aNewInstrumentWithAKnownSymbolIsRecognized() async throws {
        let bitcoin = try await database.instruments.createInstrument(InstrumentDraft(name: "Bitcoin", symbol: "BTC", kind: .crypto))
        let model = await makeModel(.opening, in: broker)
        #expect(model.assetChoice == .new)
        model.newAssetName = "BITCOIN"
        model.newAssetSymbol = "btc"
        #expect(model.matchingInstrument?.id == bitcoin.id, "Stessi nome e simbolo")

        model.newAssetName = "Bitcoin su wallet"
        #expect(model.matchingInstrument == nil, "Un altro nome: un altro strumento")
    }

    @Test func sellingOffersOnlyTheAccountsAssets() async throws {
        try await database.instruments.createInstrument(InstrumentDraft(name: "Oro", symbol: "XAU", kind: .commodity))
        let model = await makeModel(.sell, in: broker)
        #expect(model.otherInstruments.isEmpty)
    }
}
