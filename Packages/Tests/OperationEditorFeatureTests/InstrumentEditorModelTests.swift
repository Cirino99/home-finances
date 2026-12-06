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

    @Test func symbolInUseNamesTheOtherInstrument() async throws {
        try await database.instruments.createInstrument(InstrumentDraft(name: "Bitcoin", symbol: "BTC", kind: .crypto))
        let model = InstrumentEditorModel(instrumentID: nil, instruments: database.instruments)
        await model.load()
        model.name = "Altro"
        model.symbol = "btc"
        #expect(!(await model.save()))
        #expect(model.saveError == .symbolInUse("Bitcoin"))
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
