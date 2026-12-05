import Core
import Foundation
import Observation

/// Stato e regole dell'editor del trasferimento di asset tra conti (PIANO-ASSET § 5.4).
@MainActor
@Observable
public final class AssetTransferEditorModel {
    public enum LoadState: Equatable {
        case loading
        case ready
        case failed
    }

    /// Dove arrivano le quote nel conto scelto: un suo asset, o uno nuovo copiato dall'origine.
    public enum DestinationChoice: Hashable {
        case existing(AssetID)
        case new
    }

    public enum SaveError: Equatable {
        case insufficientQuantity(available: Int64)
        case destinationArchived
        case other
    }

    /// Il trasferimento da modificare; `nil` per uno nuovo.
    public let transferID: AssetTransferID?

    public var quantityText = ""
    public var targetAccountID: AccountID? {
        didSet {
            guard targetAccountID != oldValue, loadState == .ready, !isEditing else { return }
            destination = suggestedDestination()
        }
    }
    public var destination: DestinationChoice?
    public var date: Date
    public var note = ""

    public private(set) var loadState = LoadState.loading
    public private(set) var isSaving = false
    public private(set) var saveError: SaveError?
    /// L'asset da cui partono le quote.
    public private(set) var source: AssetHolding?
    /// In modifica, l'asset di destinazione, che non cambia.
    public private(set) var fixedTarget: Asset?
    public private(set) var fixedTargetAccountName: String?

    private var accounts: [Account] = []
    private var holdingsByAccount: [AccountID: [AssetHolding]] = [:]
    private var original: AssetTransfer?
    private var initialSnapshot: Snapshot?

    private let sourceID: AssetID?
    private let assets: any AssetRepository
    private let movements: any MovementRepository
    private let calendar: Calendar

    public init(
        from asset: AssetID,
        assets: any AssetRepository,
        movements: any MovementRepository,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        transferID = nil
        sourceID = asset
        self.assets = assets
        self.movements = movements
        self.calendar = calendar
        date = now
    }

    public init(
        transferID: AssetTransferID,
        assets: any AssetRepository,
        movements: any MovementRepository,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.transferID = transferID
        sourceID = nil
        self.assets = assets
        self.movements = movements
        self.calendar = calendar
        date = now
    }

    // MARK: Dati mostrati

    public var isEditing: Bool {
        transferID != nil
    }

    /// Conti attivi diversi da quello dell'origine, con la sua stessa valuta (PIANO-ASSET § 5.1).
    public var targetAccounts: [Account] {
        guard let source else { return [] }
        return accounts.filter {
            !$0.isArchived && $0.id != source.asset.accountID && $0.currency == source.asset.currency
        }
    }

    /// Senza un altro conto non c'è dove trasferire.
    public var hasNoTargetAccount: Bool {
        loadState == .ready && !isEditing && targetAccounts.isEmpty
    }

    /// Asset del conto di destinazione su cui possono arrivare le quote: non archiviati.
    public var targetAssets: [AssetHolding] {
        guard let targetAccountID else { return [] }
        return holdingsByAccount[targetAccountID, default: []].filter { !$0.asset.isArchived }
    }

    /// Quote dell'origine disponibili: in modifica, comprendono quelle del trasferimento stesso.
    /// Sono quelle di oggi; il repository controlla quelle alla data.
    public var availableQuantity: Int64? {
        guard let source else { return nil }
        return source.position.quantity + (original?.quantity ?? 0)
    }

    public var quantity: Int64? {
        AssetUnitsInput.units(from: quantityText)
    }

    public var exceedsQuantity: Bool {
        guard let quantity, let availableQuantity else { return false }
        return quantity > availableQuantity
    }

    /// Il prezzo medio con cui le quote arrivano: quello dell'origine, che si conserva. `nil` se l'origine
    /// oggi non ha più quote, per esempio in modifica dopo averle trasferite tutte.
    public var averageCost: Decimal? {
        source?.position.averageCost
    }

    public var canSave: Bool {
        loadState == .ready && !isSaving && draft != nil && !exceedsQuantity
            && (isEditing || (targetAccountID != nil && destination != nil))
    }

    public var hasChanges: Bool {
        guard let initialSnapshot else { return false }
        return snapshot != initialSnapshot
    }

    // MARK: Azioni

    public func load() async {
        do {
            let balances = try await movements.observeBalances().currentValue()
            accounts = balances.map(\.account)

            let sourceAsset: AssetID
            if let transferID {
                guard let item = try await assets.observeTransfer(transferID).currentValue() else {
                    loadState = .failed
                    return
                }
                original = item.transfer
                sourceAsset = item.fromAsset.id
                fixedTarget = item.toAsset
                fixedTargetAccountName = item.toAccountName
                quantityText = AssetUnitsInput.text(units: item.transfer.quantity)
                date = item.transfer.date.date(in: calendar) ?? date
                note = item.transfer.note ?? ""
            } else if let sourceID {
                sourceAsset = sourceID
            } else {
                loadState = .failed
                return
            }

            guard let holding = try await assets.observeHolding(sourceAsset).currentValue() else {
                loadState = .failed
                return
            }
            source = holding

            if !isEditing {
                for account in targetAccounts {
                    holdingsByAccount[account.id] = try await assets.observeHoldings(
                        account: account.id, includingArchived: false
                    ).currentValue()
                }
                quantityText = AssetUnitsInput.text(units: holding.position.quantity)
                targetAccountID = targetAccounts.first?.id
                destination = suggestedDestination()
            }
            initialSnapshot = snapshot
            loadState = .ready
        } catch {
            loadState = .failed
        }
    }

    /// `true` se il salvataggio è riuscito e l'editor può chiudersi.
    public func save() async -> Bool {
        guard canSave, let draft else { return false }
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        do {
            if let transferID {
                try await assets.updateTransfer(transferID, with: draft)
            } else if let source, let targetAccountID, let destination {
                let target: AssetTransferDestination = switch destination {
                case .existing(let id): .existing(id)
                case .new: .newAsset(in: targetAccountID)
                }
                try await assets.createTransfer(draft, from: source.asset.id, to: target)
            } else {
                return false
            }
            return true
        } catch AssetTradeError.insufficientQuantity(let available) {
            saveError = .insufficientQuantity(available: available)
        } catch AssetTradeError.assetArchived {
            saveError = .destinationArchived
        } catch {
            saveError = .other
        }
        return false
    }

    // MARK: Supporto

    /// L'asset del conto con lo stesso simbolo o, senza, lo stesso nome; altrimenti uno nuovo.
    private func suggestedDestination() -> DestinationChoice? {
        guard let source, targetAccountID != nil else { return nil }
        let match = targetAssets.first { holding in
            if let symbol = source.asset.symbol {
                return holding.asset.symbol?.caseInsensitiveCompare(symbol) == .orderedSame
            }
            return holding.asset.name.caseInsensitiveCompare(source.asset.name) == .orderedSame
        }
        return match.map { .existing($0.asset.id) } ?? .new
    }

    private struct Snapshot: Equatable {
        let quantityText: String
        let targetAccountID: AccountID?
        let destination: DestinationChoice?
        let day: Day
        let note: String
    }

    private var snapshot: Snapshot {
        Snapshot(
            quantityText: quantityText,
            targetAccountID: targetAccountID,
            destination: destination,
            day: Day(containing: date, calendar: calendar),
            note: note
        )
    }

    private var draft: AssetTransferDraft? {
        guard let quantity else { return nil }
        let draft = AssetTransferDraft(quantity: quantity, date: Day(containing: date, calendar: calendar), note: note)
        return (try? draft.validate()) == nil ? nil : draft
    }
}
