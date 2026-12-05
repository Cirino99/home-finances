import Core
import Foundation
import Observation

/// Nome, simbolo e tipo di un asset esistente (§ 8.9). Un asset nuovo nasce con il suo primo movimento,
/// in `AssetTradeEditorModel`.
@MainActor
@Observable
public final class AssetEditorModel {
    public enum LoadState: Equatable {
        case loading
        case ready
        case failed
    }

    public let assetID: AssetID
    public var name = ""
    public var symbol = ""
    public var kind = AssetKind.etf

    public private(set) var loadState = LoadState.loading
    public private(set) var isSaving = false
    public private(set) var saveFailed = false

    private var initialDraft: AssetDraft?
    private let assets: any AssetRepository

    public init(assetID: AssetID, assets: any AssetRepository) {
        self.assetID = assetID
        self.assets = assets
    }

    public var canSave: Bool {
        loadState == .ready && !isSaving && (try? draft.validate()) != nil
    }

    public var hasChanges: Bool {
        initialDraft.map { $0 != draft } ?? false
    }

    public func load() async {
        do {
            guard let holding = try await assets.observeHolding(assetID).currentValue() else {
                loadState = .failed
                return
            }
            name = holding.asset.name
            symbol = holding.asset.symbol ?? ""
            kind = holding.asset.kind
            initialDraft = draft
            loadState = .ready
        } catch {
            loadState = .failed
        }
    }

    public func save() async -> Bool {
        guard canSave else { return false }
        isSaving = true
        saveFailed = false
        defer { isSaving = false }
        do {
            try await assets.updateAsset(assetID, with: draft)
            return true
        } catch {
            saveFailed = true
            return false
        }
    }

    private var draft: AssetDraft {
        AssetDraft(name: name, symbol: symbol, kind: kind)
    }
}

/// "Aggiorna prezzo" (§ 8.9): prezzo per unità, fino a 8 decimali, e la data a cui vale.
@MainActor
@Observable
public final class AssetPriceModel {
    public enum LoadState: Equatable {
        case loading
        case ready
        case failed
    }

    public let assetID: AssetID
    public var priceText = ""
    public var date: Date

    public private(set) var loadState = LoadState.loading
    public private(set) var isSaving = false
    public private(set) var saveFailed = false
    public private(set) var holding: AssetHolding?

    private var initialPriceText = ""
    private let assets: any AssetRepository
    private let calendar: Calendar

    public init(assetID: AssetID, assets: any AssetRepository, now: Date = Date(), calendar: Calendar = .current) {
        self.assetID = assetID
        self.assets = assets
        self.calendar = calendar
        date = now
    }

    public var price: Int64? {
        AssetUnitsInput.units(from: priceText)
    }

    /// Valore della posizione con il prezzo scritto, per vedere subito l'effetto.
    public var previewValue: Int64? {
        guard let price, let holding else { return nil }
        return MinorUnits.rounding(AssetUnits.decimal(holding.position.quantity) * AssetUnits.decimal(price))
    }

    public var canSave: Bool {
        loadState == .ready && !isSaving && price != nil
    }

    public var hasChanges: Bool {
        loadState == .ready && priceText != initialPriceText
    }

    public func load() async {
        do {
            guard let holding = try await assets.observeHolding(assetID).currentValue() else {
                loadState = .failed
                return
            }
            self.holding = holding
            priceText = holding.asset.currentPrice.map { AssetUnitsInput.text(units: $0) } ?? ""
            initialPriceText = priceText
            loadState = .ready
        } catch {
            loadState = .failed
        }
    }

    public func save() async -> Bool {
        guard canSave, let price else { return false }
        isSaving = true
        saveFailed = false
        defer { isSaving = false }
        do {
            try await assets.updatePrice(assetID, price: price, date: Day(containing: date, calendar: calendar))
            return true
        } catch {
            saveFailed = true
            return false
        }
    }
}
