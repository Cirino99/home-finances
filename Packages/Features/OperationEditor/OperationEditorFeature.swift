import Core
import Foundation
import Observation

/// Stato e regole dell'editor di un'operazione (§ 8.5). La vista si limita a mostrarli.
@MainActor
@Observable
public final class OperationEditorModel {
    public enum LoadState: Equatable {
        case loading
        case ready
        case failed
    }

    public let request: EditorRequest

    public var kind: OperationKind {
        didSet {
            guard kind != oldValue else { return }
            // Una categoria dell'altro tipo non è più valida (§ 8.5).
            if let categoryID, !visibleCategories.contains(where: { $0.id == categoryID }) {
                self.categoryID = nil
            }
            // Nell'inserimento rapido la categoria proposta è l'ultima usata del nuovo tipo (G3).
            if categoryID == nil, !isEditing {
                categoryID = lastUsedCategories[kind]
            }
        }
    }
    public var amountText = ""
    public var categoryID: CategoryID?
    public var date: Date
    public var accountID: AccountID?
    public var note = ""

    public private(set) var loadState = LoadState.loading
    public private(set) var isSaving = false
    public private(set) var saveFailed = false

    private var categories: [OperationCategory] = []
    private var accounts: [Account] = []
    /// Operazioni per categoria negli ultimi `usageWindowDays` giorni: ordina le categorie più usate.
    private var categoryUsage: [CategoryID: Int] = [:]
    private var lastUsedCategories: [OperationKind: CategoryID] = [:]
    /// Una categoria o un conto archiviati restano selezionabili per l'operazione che già li usa.
    private var originalCategoryID: CategoryID?
    private var originalAccountID: AccountID?
    private var initialSnapshot: Snapshot?

    private let operations: any OperationRepository
    private let categoryRepository: any CategoryRepository
    private let accountRepository: any AccountRepository
    private let calendar: Calendar

    /// Categorie in evidenza nell'inserimento rapido, e giorni su cui se ne conta l'uso (G3).
    public static let quickCategoryCount = 5
    static let usageWindowDays = 90

    public init(
        request: EditorRequest,
        operations: any OperationRepository,
        categories: any CategoryRepository,
        accounts: any AccountRepository,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.request = request
        self.operations = operations
        categoryRepository = categories
        accountRepository = accounts
        self.calendar = calendar
        date = now
        if case .new(let kind?) = request {
            self.kind = kind
        } else {
            kind = .expense
        }
    }

    // MARK: Dati mostrati

    public var isEditing: Bool {
        if case .edit = request { true } else { false }
    }

    public var visibleCategories: [OperationCategory] {
        categories.filter { $0.kind == kind && (!$0.isArchived || $0.id == originalCategoryID) }
    }

    public var visibleAccounts: [Account] {
        accounts.filter { !$0.isArchived || $0.id == originalAccountID }
    }

    /// Le categorie a pulsante dell'inserimento rapido (G3): le più usate del tipo negli ultimi 90 giorni, poi le
    /// altre nell'ordine dell'elenco. Una categoria scelta da "Tutte…" entra in testa, così si vede che è scelta.
    public var quickCategories: [OperationCategory] {
        let ranked = visibleCategories.filter { !$0.isArchived }.enumerated().sorted { lhs, rhs in
            let lhsUsage = categoryUsage[lhs.element.id] ?? 0
            let rhsUsage = categoryUsage[rhs.element.id] ?? 0
            return lhsUsage != rhsUsage ? lhsUsage > rhsUsage : lhs.offset < rhs.offset
        }.map(\.element)
        var quick = Array(ranked.prefix(Self.quickCategoryCount))
        if let categoryID, !quick.contains(where: { $0.id == categoryID }),
           let selected = visibleCategories.first(where: { $0.id == categoryID }) {
            if quick.count == Self.quickCategoryCount { quick.removeLast() }
            quick.insert(selected, at: 0)
        }
        return quick
    }

    public var selectedAccount: Account? {
        accounts.first { $0.id == accountID }
    }

    /// Valuta del conto scelto, mostrata accanto all'importo.
    public var currency: String? {
        accounts.first { $0.id == accountID }?.currency
    }

    /// Con un solo conto il selettore è nascosto (§ 8.5).
    public var showsAccountPicker: Bool {
        visibleAccounts.count > 1
    }

    public var canSave: Bool {
        loadState == .ready && !isSaving && draft != nil
    }

    public var hasChanges: Bool {
        guard let initialSnapshot else { return false }
        return snapshot != initialSnapshot
    }

    // MARK: Azioni

    public func load() async {
        do {
            categories = try await categoryRepository.observeCategories(includingArchived: true).currentValue()
            accounts = try await accountRepository.observeAccounts(includingArchived: true).currentValue()

            switch request {
            case .new:
                accountID = try await lastUsedAccount() ?? visibleAccounts.first?.id
                for kind in [OperationKind.expense, .income] {
                    lastUsedCategories[kind] = try await lastUsedCategory(of: kind)
                }
                categoryID = lastUsedCategories[kind]
                let since = calendar.date(byAdding: .day, value: -Self.usageWindowDays, to: date) ?? date
                categoryUsage = try await operations.categoryUsage(since: Day(containing: since, calendar: calendar))
            case .edit(let id):
                guard let operation = try await operations.operation(id) else {
                    loadState = .failed
                    return
                }
                originalCategoryID = operation.categoryID
                originalAccountID = operation.accountID
                kind = operation.kind
                amountText = AmountInput.text(minorUnits: operation.amount)
                categoryID = operation.categoryID
                accountID = operation.accountID
                date = operation.date.date(in: calendar) ?? date
                note = operation.note ?? ""
            case .newTransfer, .editTransfer, .newTrade, .editTrade,
                 .newAssetTransfer, .editAssetTransfer, .newInstrument, .editInstrument, .updateInstrumentPrice:
                // La radice apre gli altri editor per queste richieste: qui non sono valide.
                loadState = .failed
                return
            }
            initialSnapshot = snapshot
            loadState = .ready
        } catch {
            loadState = .failed
        }
    }

    /// Un tasto del tastierino dell'inserimento rapido, o della tastiera fisica (G3).
    public func press(_ key: AmountKey) {
        amountText = AmountInput.applying(key, to: amountText)
    }

    /// `true` se il salvataggio è riuscito e l'editor può chiudersi.
    public func save() async -> Bool {
        guard canSave, let draft else { return false }
        isSaving = true
        saveFailed = false
        defer { isSaving = false }
        do {
            switch request {
            case .new:
                try await operations.create(draft)
            case .edit(let id):
                try await operations.update(id, with: draft)
            case .newTransfer, .editTransfer, .newTrade, .editTrade,
                 .newAssetTransfer, .editAssetTransfer, .newInstrument, .editInstrument, .updateInstrumentPrice:
                return false
            }
            return true
        } catch {
            saveFailed = true
            return false
        }
    }

    // MARK: Supporto

    private struct Snapshot: Equatable {
        let kind: OperationKind
        let amountText: String
        let categoryID: CategoryID?
        let day: Day
        let accountID: AccountID?
        let note: String
    }

    private var snapshot: Snapshot {
        Snapshot(
            kind: kind,
            amountText: amountText,
            categoryID: categoryID,
            day: Day(containing: date, calendar: calendar),
            accountID: accountID,
            note: note
        )
    }

    /// L'operazione da salvare, o `nil` se il modulo non è valido.
    private var draft: OperationDraft? {
        guard let amount = AmountInput.minorUnits(from: amountText),
              let categoryID, visibleCategories.contains(where: { $0.id == categoryID }),
              let accountID else { return nil }
        let draft = OperationDraft(
            kind: kind,
            amount: amount,
            date: Day(containing: date, calendar: calendar),
            accountID: accountID,
            categoryID: categoryID,
            note: note
        )
        return (try? draft.validate()) == nil ? nil : draft
    }

    /// Categoria dell'ultima operazione del tipo (§ 8.5), se non è stata archiviata.
    private func lastUsedCategory(of kind: OperationKind) async throws -> CategoryID? {
        let latest = try await operations.observeItems(OperationQuery(kind: kind, limit: 1)).currentValue()
        guard let id = latest.first?.operation.categoryID,
              categories.contains(where: { $0.id == id && $0.kind == kind && !$0.isArchived }) else { return nil }
        return id
    }

    /// Conto dell'ultima operazione, di qualunque tipo (G3), se non è stato archiviato.
    private func lastUsedAccount() async throws -> AccountID? {
        let latest = try await operations.observeItems(OperationQuery(limit: 1)).currentValue()
        guard let id = latest.first?.operation.accountID,
              visibleAccounts.contains(where: { $0.id == id }) else { return nil }
        return id
    }
}
