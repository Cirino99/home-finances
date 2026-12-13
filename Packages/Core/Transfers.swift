import Foundation

public typealias TransferID = EntityID<AccountTransfer>

/// Spostamento di liquidità da un conto a un altro (§ 6.2, migrazione `v2`).
/// Non è né un'entrata né un'uscita: non entra nei totali del mese (§ 6.4).
public struct AccountTransfer: Identifiable, Equatable, Sendable {
    public let id: TransferID
    /// Unità minori, sempre positive.
    public var amount: Int64
    /// Valuta del conto di origine, uguale a quella di destinazione.
    public var currency: String
    public var date: Day
    public var fromAccountID: AccountID
    public var toAccountID: AccountID
    public var note: String?
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: TransferID,
        amount: Int64,
        currency: String,
        date: Day,
        fromAccountID: AccountID,
        toAccountID: AccountID,
        note: String?,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.amount = amount
        self.currency = currency
        self.date = date
        self.fromAccountID = fromAccountID
        self.toAccountID = toAccountID
        self.note = note
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Importo visto da `account`: negativo se esce, positivo se entra.
    /// `nil` se il conto non c'entra o non è indicato: senza un conto di riferimento un trasferimento non ha segno.
    public func signedAmount(for account: AccountID?) -> Int64? {
        if account == fromAccountID {
            -amount
        } else if account == toAccountID {
            amount
        } else {
            nil
        }
    }
}

public enum TransferDraftError: Error, Equatable {
    case amountNotPositive
    case sameAccount
    case noteTooLong
}

/// Contenuto di un trasferimento da creare o modificare, con le regole dell'editor (§ 8.8).
public struct TransferDraft: Equatable, Sendable {
    public static let maxNoteLength = OperationDraft.maxNoteLength

    public var amount: Int64
    public var date: Day
    public var fromAccountID: AccountID
    public var toAccountID: AccountID
    public var note: String?

    public init(amount: Int64, date: Day, fromAccountID: AccountID, toAccountID: AccountID, note: String? = nil) {
        self.amount = amount
        self.date = date
        self.fromAccountID = fromAccountID
        self.toAccountID = toAccountID
        self.note = note
    }

    /// Nota senza spazi ai bordi; vuota diventa `nil`.
    public var normalizedNote: String? {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    public func validate() throws {
        guard amount > 0 else { throw TransferDraftError.amountNotPositive }
        guard fromAccountID != toAccountID else { throw TransferDraftError.sameAccount }
        guard (normalizedNote?.count ?? 0) <= Self.maxNoteLength else { throw TransferDraftError.noteTooLong }
    }

    /// "Inverti" dell'editor: origine e destinazione si scambiano.
    public mutating func swapAccounts() {
        swap(&fromAccountID, &toAccountID)
    }
}

/// Riga di un elenco: il trasferimento con i nomi dei due conti.
public struct TransferListItem: Identifiable, Equatable, Sendable {
    public let transfer: AccountTransfer
    public let fromAccountName: String
    public let toAccountName: String

    public init(transfer: AccountTransfer, fromAccountName: String, toAccountName: String) {
        self.transfer = transfer
        self.fromAccountName = fromAccountName
        self.toAccountName = toAccountName
    }

    public var id: TransferID { transfer.id }

    /// "Conto A → Conto B", titolo della riga e colonna `conto` del CSV (§ 8.8, § 10.5).
    public var title: String {
        "\(fromAccountName) → \(toAccountName)"
    }

    /// Il titolo visto da un conto (MIGLIORIE-GRAFICHE C1): "Verso Risparmi" se i soldi escono, "Da Conto principale"
    /// se entrano. "Conto A → Conto B" se il conto non c'entra o non è indicato.
    public func title(for account: AccountID?) -> String {
        if account == transfer.fromAccountID {
            String(localized: "Verso \(toAccountName)")
        } else if account == transfer.toAccountID {
            String(localized: "Da \(fromAccountName)")
        } else {
            title
        }
    }
}

// MARK: Movimenti

/// Identificatore di una riga dello Storico: un'operazione, un trasferimento, un acquisto o una vendita.
public enum MovementID: Hashable, Sendable {
    case operation(OperationID)
    case transfer(TransferID)
    case assetTrade(AssetTradeID)
    case assetTransfer(AssetTransferID)
}

/// Un movimento degli elenchi: operazione, trasferimento, acquisto o vendita di un asset (§ 8.3, § 8.9).
/// Gli asset già posseduti non sono movimenti di liquidità: compaiono solo nel dettaglio dell'asset.
public enum MovementListItem: Identifiable, Equatable, Sendable {
    case operation(OperationListItem)
    case transfer(TransferListItem)
    case assetTrade(AssetTradeListItem)
    /// Quote di un asset spostate su un altro conto (PIANO-ASSET § 5.3): un movimento senza importo.
    case assetTransfer(AssetTransferListItem)

    public var id: MovementID {
        switch self {
        case .operation(let item): .operation(item.id)
        case .transfer(let item): .transfer(item.id)
        case .assetTrade(let item): .assetTrade(item.id)
        case .assetTransfer(let item): .assetTransfer(item.id)
        }
    }

    public var date: Day {
        switch self {
        case .operation(let item): item.operation.date
        case .transfer(let item): item.transfer.date
        case .assetTrade(let item): item.trade.date
        case .assetTransfer(let item): item.transfer.date
        }
    }

    public var createdAt: Date {
        switch self {
        case .operation(let item): item.operation.createdAt
        case .transfer(let item): item.transfer.createdAt
        case .assetTrade(let item): item.trade.createdAt
        case .assetTransfer(let item): item.transfer.createdAt
        }
    }

    public var currency: String {
        switch self {
        case .operation(let item): item.operation.currency
        case .transfer(let item): item.transfer.currency
        case .assetTrade(let item): item.asset.currency
        case .assetTransfer(let item): item.fromAsset.currency
        }
    }

    /// Importo con segno: per un'operazione dipende dal tipo, per un trasferimento dal conto
    /// di riferimento (§ 8.3), per un acquisto o una vendita dalla liquidità ("−" e "+").
    /// `nil` per un trasferimento senza conto di riferimento e per un trasferimento di asset, che non ha importo.
    public func signedAmount(for account: AccountID?) -> Int64? {
        switch self {
        case .operation(let item):
            item.operation.kind == .income ? item.operation.amount : -item.operation.amount
        case .transfer(let item):
            item.transfer.signedAmount(for: account)
        case .assetTrade(let item):
            item.signedAmount
        case .assetTransfer:
            nil
        }
    }
}

/// Tipo di movimento per il filtro dello Storico: Entrate, Uscite, Trasferimenti, Investimenti (§ 8.3).
/// Entrate e Uscite sono le operazioni: acquisti e vendite stanno sotto Investimenti.
public enum MovementKind: String, Sendable, CaseIterable {
    case income
    case expense
    case transfer
    case investment

    public init(_ kind: OperationKind) {
        switch kind {
        case .income: self = .income
        case .expense: self = .expense
        }
    }

    /// Il tipo di operazione corrispondente; `nil` per trasferimenti e investimenti.
    public var operationKind: OperationKind? {
        switch self {
        case .income: .income
        case .expense: .expense
        case .transfer, .investment: nil
        }
    }
}

/// Filtri, ricerca e pagina dell'elenco dei movimenti (§ 8.3).
public struct MovementQuery: Equatable, Sendable {
    public static let defaultPageSize = OperationQuery.defaultPageSize

    /// Un mese o un anno; `nil` per tutti i movimenti.
    public var period: StatisticsPeriod?
    /// Cerca nella nota, nel nome della categoria e nel nome del conto, o dei due conti di un trasferimento,
    /// e nel nome e nel simbolo dell'asset.
    public var searchText: String?
    public var kind: MovementKind?
    public var categoryID: CategoryID?
    /// Operazioni del conto e trasferimenti in cui il conto è origine o destinazione.
    public var accountID: AccountID?
    /// Solo gli acquisti o solo le vendite di asset: i movimenti di "Acquisti di asset" o "Vendite di asset" nelle
    /// Statistiche (§ 8.10), che come le categorie si aprono. Esclude tutto il resto.
    public var assetTradeKind: AssetTradeKind?
    public var limit: Int
    public var offset: Int

    public init(
        period: StatisticsPeriod? = nil,
        searchText: String? = nil,
        kind: MovementKind? = nil,
        categoryID: CategoryID? = nil,
        accountID: AccountID? = nil,
        assetTradeKind: AssetTradeKind? = nil,
        limit: Int = MovementQuery.defaultPageSize,
        offset: Int = 0
    ) {
        self.period = period
        self.searchText = searchText
        self.kind = kind
        self.categoryID = categoryID
        self.accountID = accountID
        self.assetTradeKind = assetTradeKind
        self.limit = limit
        self.offset = offset
    }

    public var includesOperations: Bool {
        (kind == nil || kind?.operationKind != nil) && assetTradeKind == nil
    }

    /// Una categoria scelta esclude i trasferimenti, che non ne hanno.
    public var includesTransfers: Bool {
        (kind == nil || kind == .transfer) && categoryID == nil && assetTradeKind == nil
    }

    /// Acquisti e vendite di asset: nemmeno loro hanno una categoria.
    public var includesAssetTrades: Bool {
        (kind == nil || kind == .investment) && categoryID == nil
    }

    /// Trasferimenti di asset, sotto "Investimenti" come acquisti e vendite (PIANO-ASSET § 5.3).
    public var includesAssetTransfers: Bool {
        includesAssetTrades && assetTradeKind == nil
    }
}

// MARK: Saldi

/// Saldo di un conto e i movimenti che lo compongono (§ 6.4). Contano tutti, anche quelli con data futura.
public struct AccountBalance: Identifiable, Equatable, Sendable {
    public let account: Account
    public let income: Int64
    public let expense: Int64
    /// Trasferimenti ricevuti.
    public let received: Int64
    /// Trasferimenti inviati.
    public let sent: Int64
    /// Acquisti di asset: escono dalla liquidità.
    public let bought: Int64
    /// Vendite di asset: entrano nella liquidità.
    public let sold: Int64
    /// Valore degli asset del conto, archiviati compresi (§ 6.4).
    public let assetsValue: Int64
    /// Asset con quantità diversa da zero: il conto "ha asset" anche se valgono zero.
    public let openAssetCount: Int

    public init(
        account: Account,
        income: Int64 = 0,
        expense: Int64 = 0,
        received: Int64 = 0,
        sent: Int64 = 0,
        bought: Int64 = 0,
        sold: Int64 = 0,
        assetsValue: Int64 = 0,
        openAssetCount: Int = 0
    ) {
        self.account = account
        self.income = income
        self.expense = expense
        self.received = received
        self.sent = sent
        self.bought = bought
        self.sold = sold
        self.assetsValue = assetsValue
        self.openAssetCount = openAssetCount
    }

    public var id: AccountID { account.id }

    /// Liquidità: saldo iniziale + entrate − uscite + trasferimenti ricevuti − trasferimenti inviati
    /// − acquisti + vendite. I carichi di asset già posseduti non contano.
    public var balance: Int64 {
        account.initialBalance + income - expense + received - sent - bought + sold
    }

    public var hasAssets: Bool {
        openAssetCount > 0
    }

    /// Liquidità + valore degli asset.
    public var netWorth: Int64 {
        balance + assetsValue
    }

    /// Saldo totale, cioè la liquidità di tutti i conti, archiviati compresi (§ 6.4).
    public static func total(of balances: [AccountBalance]) -> Int64 {
        balances.reduce(0) { $0 + $1.balance }
    }

    /// Valore degli asset di tutti i conti, archiviati compresi.
    public static func totalAssets(of balances: [AccountBalance]) -> Int64 {
        balances.reduce(0) { $0 + $1.assetsValue }
    }

    /// Patrimonio totale: liquidità + asset di tutti i conti, archiviati compresi (§ 6.4).
    public static func totalNetWorth(of balances: [AccountBalance]) -> Int64 {
        balances.reduce(0) { $0 + $1.netWorth }
    }
}
