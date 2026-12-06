import Core
import Foundation
import Observation

/// Stato e regole dell'editor di acquisto, vendita e asset già posseduto (§ 8.9).
///
/// Quantità e prezzo unitario danno il totale, arrotondato al centesimo; il totale si può correggere
/// con l'importo esatto del broker, e da lì non si ricalcola più.
@MainActor
@Observable
public final class AssetTradeEditorModel {
    public enum LoadState: Equatable {
        case loading
        case ready
        case failed
    }

    /// Cosa si compra o si vende (PIANO-ANAGRAFICA-ASSET § 2.6): un asset del conto, uno strumento dell'anagrafica
    /// che il conto non ha ancora, o uno strumento nuovo, creato insieme al movimento.
    public enum AssetChoice: Hashable {
        case existing(AssetID)
        case instrument(InstrumentID)
        case new
    }

    /// Il movimento da modificare; `nil` per uno nuovo.
    public let tradeID: AssetTradeID?
    public private(set) var kind: AssetTradeKind

    public var assetChoice: AssetChoice? {
        didSet {
            guard assetChoice != oldValue, loadState == .ready, tradeID == nil else { return }
            prefillPrice()
        }
    }
    public var newAssetName = ""
    public var newAssetSymbol = ""
    public var newAssetKind = AssetKind.etf

    public var quantityText = "" {
        didSet { recalculateTotal() }
    }
    public var priceText = "" {
        didSet { recalculateTotal() }
    }
    /// Si scrive con `setTotal(_:)`: un totale scritto a mano non si ricalcola più.
    public private(set) var totalText = ""
    public private(set) var isTotalEdited = false
    public var date: Date
    public var note = ""

    public private(set) var loadState = LoadState.loading
    public private(set) var isSaving = false
    /// Motivo del rifiuto dell'ultimo salvataggio, da mostrare sotto il modulo.
    public private(set) var saveError: SaveError?

    public enum SaveError: Equatable {
        case insufficientLiquidity(available: Int64)
        case insufficientQuantity(available: Int64)
        case assetArchived
        case other
    }

    private var accountID: AccountID?
    private var holdings: [AssetHolding] = []
    private var instrumentSummaries: [InstrumentSummary] = []
    private var liquidity: Int64?
    private var original: AssetTrade?
    private var initialSnapshot: Snapshot?

    private let requestedAsset: AssetID?
    private let assets: any AssetRepository
    private let instruments: any InstrumentRepository
    private let movements: any MovementRepository
    private let calendar: Calendar

    /// Nuovo movimento nel conto `account`, partendo da `asset` se c'è.
    public init(
        kind: AssetTradeKind,
        account: AccountID,
        asset: AssetID? = nil,
        assets: any AssetRepository,
        instruments: any InstrumentRepository,
        movements: any MovementRepository,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        tradeID = nil
        self.kind = kind
        accountID = account
        requestedAsset = asset
        self.assets = assets
        self.instruments = instruments
        self.movements = movements
        self.calendar = calendar
        date = now
    }

    /// Modifica di un movimento esistente: tipo e asset restano quelli.
    public init(
        tradeID: AssetTradeID,
        assets: any AssetRepository,
        instruments: any InstrumentRepository,
        movements: any MovementRepository,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.tradeID = tradeID
        kind = .buy
        accountID = nil
        requestedAsset = nil
        self.assets = assets
        self.instruments = instruments
        self.movements = movements
        self.calendar = calendar
        date = now
    }

    // MARK: Dati mostrati

    public var isEditing: Bool {
        tradeID != nil
    }

    /// Asset tra cui scegliere: in vendita solo quelli posseduti, in acquisto e carico quelli non archiviati.
    /// In modifica, l'asset del movimento, anche se archiviato.
    public var selectableAssets: [AssetHolding] {
        holdings.filter { holding in
            if holding.asset.id == original?.assetID { return true }
            switch kind {
            case .sell: return holding.position.isOpen
            case .buy, .opening: return !holding.asset.isArchived
            }
        }
    }

    /// In acquisto e carico si può creare un asset nuovo; in vendita no, e nemmeno in modifica.
    public var canCreateAsset: Bool {
        kind != .sell && !isEditing
    }

    /// Gli strumenti dell'anagrafica che il conto non ha ancora, tra cui scegliere in acquisto e carico.
    public var otherInstruments: [Instrument] {
        guard canCreateAsset else { return [] }
        let owned = Set(holdings.map(\.asset.instrumentID))
        return instrumentSummaries.map(\.instrument).filter { !$0.isArchived && !owned.contains($0.id) }
    }

    /// Lo strumento dell'anagrafica con il nome e il simbolo scritti per uno nuovo: salvando si userà quello
    /// (PIANO-ANAGRAFICA-ASSET, decisione 8).
    public var matchingInstrument: Instrument? {
        guard isNewAsset else { return nil }
        let draft = AssetDraft(name: newAssetName, symbol: newAssetSymbol, kind: newAssetKind)
        guard let symbol = draft.normalizedSymbol else { return nil }
        return instrumentSummaries.map(\.instrument).first { instrument in
            instrument.symbol?.caseInsensitiveCompare(symbol) == .orderedSame
                && instrument.name.caseInsensitiveCompare(draft.normalizedName) == .orderedSame
        }
    }

    public var isNewAsset: Bool {
        assetChoice == .new
    }

    public var selectedHolding: AssetHolding? {
        guard case .existing(let id) = assetChoice else { return nil }
        return holdings.first { $0.asset.id == id }
    }

    /// Valuta del conto, mostrata accanto agli importi.
    public private(set) var currency: String?

    /// Liquidità disponibile per un acquisto: in modifica, il movimento vecchio non c'è più.
    public var availableLiquidity: Int64? {
        guard let liquidity else { return nil }
        return liquidity - (original.map { $0.kind.liquidityChange(amount: $0.amount) } ?? 0)
    }

    /// Quantità posseduta, per la vendita: in modifica, comprende quella venduta dal movimento stesso.
    /// È quella di oggi; il repository controlla quella alla data della vendita.
    public var availableQuantity: Int64? {
        guard let holding = selectedHolding else { return nil }
        var quantity = holding.position.quantity
        if let original {
            switch original.kind {
            case .sell: quantity += original.quantity
            case .buy, .opening: quantity -= original.quantity
            }
        }
        return max(quantity, 0)
    }

    public var quantity: Int64? {
        AssetUnitsInput.units(from: quantityText)
    }

    public var total: Int64? {
        AmountInput.minorUnits(from: totalText)
    }

    /// L'acquisto supera la liquidità: non si salva (§ 8.9).
    public var exceedsLiquidity: Bool {
        guard kind == .buy, let total, let availableLiquidity else { return false }
        return total > availableLiquidity
    }

    /// La vendita supera la quantità posseduta: non si salva.
    public var exceedsQuantity: Bool {
        guard kind == .sell, let quantity, let availableQuantity else { return false }
        return quantity > availableQuantity
    }

    public var canSave: Bool {
        loadState == .ready && !isSaving && tradeDraft != nil && newAssetDraftIfNeeded != nil
            && !exceedsLiquidity && !exceedsQuantity
    }

    public var hasChanges: Bool {
        guard let initialSnapshot else { return false }
        return snapshot != initialSnapshot
    }

    // MARK: Azioni

    /// Totale scritto a mano: è l'importo esatto del broker, e non si ricalcola più.
    public func setTotal(_ text: String) {
        totalText = text
        isTotalEdited = true
    }

    /// Torna al totale calcolato da quantità e prezzo.
    public func recalculateTotalFromPrice() {
        isTotalEdited = false
        recalculateTotal()
    }

    public func load() async {
        do {
            if let tradeID {
                guard let item = try await assets.observeTrade(tradeID).currentValue() else {
                    loadState = .failed
                    return
                }
                original = item.trade
                kind = item.trade.kind
                accountID = item.asset.accountID
            }
            guard let accountID else {
                loadState = .failed
                return
            }
            holdings = try await assets.observeHoldings(account: accountID, includingArchived: true).currentValue()
            if !isEditing {
                instrumentSummaries = try await instruments.observeInstruments(includingArchived: true).currentValue()
            }
            let balance = try await movements.observeBalances().currentValue().first { $0.account.id == accountID }
            guard let balance else {
                loadState = .failed
                return
            }
            liquidity = balance.balance
            currency = balance.account.currency

            if let original {
                assetChoice = .existing(original.assetID)
                quantityText = AssetUnitsInput.text(units: original.quantity)
                priceText = AssetUnitsInput.text(units: TradeMath.unitPriceUnits(amount: original.amount, quantity: original.quantity))
                // Il totale salvato è quello vero: si ricalcola solo se coincide con quantità × prezzo.
                totalText = AmountInput.text(minorUnits: original.amount)
                isTotalEdited = TradeMath.total(quantity: original.quantity, unitPrice: AssetUnitsInput.units(from: priceText) ?? 0) != original.amount
                date = original.date.date(in: calendar) ?? date
                note = original.note ?? ""
            } else {
                let requested = selectableAssets.first { $0.asset.id == requestedAsset }
                if let requested {
                    assetChoice = .existing(requested.asset.id)
                } else if canCreateAsset, kind == .opening || selectableAssets.isEmpty {
                    // Un asset posseduto da registrare è di solito nuovo; senza asset, si compra uno nuovo.
                    assetChoice = .new
                } else {
                    assetChoice = selectableAssets.first.map { .existing($0.asset.id) } ?? (canCreateAsset ? .new : nil)
                }
                prefillPrice()
            }
            initialSnapshot = snapshot
            loadState = .ready
        } catch {
            loadState = .failed
        }
    }

    /// `true` se il salvataggio è riuscito e l'editor può chiudersi.
    public func save() async -> Bool {
        guard canSave, let tradeDraft else { return false }
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        do {
            if let tradeID {
                try await assets.updateTrade(tradeID, with: tradeDraft)
            } else if isNewAsset, let accountID, let assetDraft = newAssetDraftIfNeeded ?? nil {
                try await assets.createAsset(assetDraft, in: accountID, firstTrade: tradeDraft)
            } else if case .existing(let assetID) = assetChoice {
                try await assets.createTrade(tradeDraft, for: assetID)
            } else if case .instrument(let instrumentID) = assetChoice, let accountID {
                try await assets.createAsset(instrument: instrumentID, in: accountID, firstTrade: tradeDraft)
            } else {
                return false
            }
            return true
        } catch AssetTradeError.insufficientLiquidity(let available) {
            saveError = .insufficientLiquidity(available: available)
        } catch AssetTradeError.insufficientQuantity(let available) {
            saveError = .insufficientQuantity(available: available)
        } catch AssetTradeError.assetArchived {
            saveError = .assetArchived
        } catch InstrumentError.archived {
            saveError = .assetArchived
        } catch {
            saveError = .other
        }
        return false
    }

    // MARK: Supporto

    /// In acquisto e vendita il prezzo parte dal prezzo attuale dell'asset; un asset posseduto si registra
    /// con il suo prezzo medio di carico, che l'app non conosce.
    private func prefillPrice() {
        guard kind != .opening else { return }
        let price: Int64? = switch assetChoice {
        case .existing: selectedHolding?.asset.currentPrice
        case .instrument(let id): instrumentSummaries.first { $0.id == id }?.currentPrice?.price
        case .new, nil: nil
        }
        guard let price, price > 0 else { return }
        priceText = AssetUnitsInput.text(units: price)
    }

    private func recalculateTotal() {
        guard !isTotalEdited else { return }
        guard let quantity, let price = AssetUnitsInput.units(from: priceText),
              let total = TradeMath.total(quantity: quantity, unitPrice: price), total > 0
        else {
            totalText = ""
            return
        }
        totalText = AmountInput.text(minorUnits: total)
    }

    private struct Snapshot: Equatable {
        let assetChoice: AssetChoice?
        let newAssetName: String
        let newAssetSymbol: String
        let newAssetKind: AssetKind
        let quantityText: String
        let totalText: String
        let day: Day
        let note: String
    }

    private var snapshot: Snapshot {
        Snapshot(
            assetChoice: assetChoice,
            newAssetName: newAssetName,
            newAssetSymbol: newAssetSymbol,
            newAssetKind: newAssetKind,
            quantityText: quantityText,
            totalText: totalText,
            day: Day(containing: date, calendar: calendar),
            note: note
        )
    }

    /// Il movimento da salvare, o `nil` se il modulo non è valido.
    private var tradeDraft: AssetTradeDraft? {
        guard let quantity, let total, assetChoice != nil else { return nil }
        let draft = AssetTradeDraft(
            kind: kind,
            quantity: quantity,
            amount: total,
            date: Day(containing: date, calendar: calendar),
            note: note
        )
        return (try? draft.validate()) == nil ? nil : draft
    }

    /// `.some(nil)` se non serve un asset nuovo, `.some(draft)` se serve ed è valido, `nil` se serve e non lo è.
    private var newAssetDraftIfNeeded: AssetDraft?? {
        guard isNewAsset else { return .some(nil) }
        let draft = AssetDraft(name: newAssetName, symbol: newAssetSymbol, kind: newAssetKind)
        return (try? draft.validate()) == nil ? nil : .some(draft)
    }
}
