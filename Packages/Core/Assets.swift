import Foundation

public typealias AssetID = EntityID<Asset>
public typealias AssetTradeID = EntityID<AssetTrade>
public typealias AssetTransferID = EntityID<AssetTransfer>

// MARK: Quantità e prezzi

/// Quantità e prezzi degli asset con 8 decimali (§ 6.1), per le frazioni di criptovalute ed ETF
/// e per i prezzi sotto il centesimo. Mai `Double`.
public enum AssetUnits {
    public static let fractionDigits = 8
    public static let perUnit: Int64 = 100_000_000

    public static func from(_ value: Decimal) throws -> Int64 {
        try DecimalText.scaled(value, by: perUnit)
    }

    public static func decimal(_ units: Int64) -> Decimal {
        Decimal(units) / Decimal(perUnit)
    }
}

/// Testo dei campi quantità e prezzo degli editor (§ 8.9): come l'importo, ma fino a 8 decimali.
public enum AssetUnitsInput {
    public static func units(from text: String) -> Int64? {
        DecimalText.value(from: text, maxFractionDigits: AssetUnits.fractionDigits)
            .flatMap { try? AssetUnits.from($0) }
    }

    /// Testo con cui precompilare un campo, senza zeri inutili: "12,5" e non "12,50000000".
    public static func text(units: Int64, locale: Locale = .current) -> String {
        AssetUnits.decimal(units).formatted(
            .number.precision(.fractionLength(0...AssetUnits.fractionDigits)).grouping(.never).locale(locale)
        )
    }
}

/// Formattazione di quantità e prezzi per unità, con la `Locale` dell'utente.
public enum AssetUnitsFormat {
    /// "12,5" o "0,00012345": tutti i decimali che servono, fino a 8.
    public static func quantity(_ units: Int64, locale: Locale = .current) -> String {
        AssetUnits.decimal(units).formatted(
            .number.precision(.fractionLength(0...AssetUnits.fractionDigits)).locale(locale)
        )
    }

    /// Prezzo per unità con la valuta: almeno 2 decimali, di più solo se servono ("0,00001234 €").
    public static func price(_ units: Int64, currency: String, locale: Locale = .current) -> String {
        AssetUnits.decimal(units).formatted(
            .currency(code: currency).precision(.fractionLength(2...AssetUnits.fractionDigits)).locale(locale)
        )
    }
}

// MARK: Asset

/// Tipo di asset: serve per il simbolo e per raggruppare, non cambia i calcoli (§ 8.9).
public enum AssetKind: String, Sendable, CaseIterable, Codable {
    case stock
    case etf
    case bond
    case crypto
    case commodity
    case other
}

/// La posizione di uno strumento in un conto (§ 6.2, PIANO-ANAGRAFICA-ASSET § 2.1): al massimo una per
/// strumento in ogni conto, ognuna con i suoi movimenti e il suo prezzo medio. Nome, simbolo, tipo, valuta e
/// prezzo attuale sono dello strumento (`Instrument`): qui arrivano dalla lettura, per comodità di chi li mostra.
public struct Asset: Identifiable, Equatable, Sendable {
    public let id: AssetID
    public let accountID: AccountID
    public let instrumentID: InstrumentID
    public var name: String
    /// Ticker, facoltativo: "VWCE", "BTC".
    public var symbol: String?
    public var kind: AssetKind
    /// Quella dello strumento, uguale a quella del conto.
    public var currency: String
    /// L'ultimo prezzo dello storico dello strumento, per unità con 8 decimali (`AssetUnits`). `nil` se non ce n'è.
    public var currentPrice: Int64?
    public var currentPriceDate: Day?
    public var isArchived: Bool
    public var sortOrder: Int
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: AssetID,
        accountID: AccountID,
        instrumentID: InstrumentID,
        name: String,
        symbol: String?,
        kind: AssetKind,
        currency: String,
        currentPrice: Int64?,
        currentPriceDate: Day?,
        isArchived: Bool,
        sortOrder: Int,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.accountID = accountID
        self.instrumentID = instrumentID
        self.name = name
        self.symbol = symbol
        self.kind = kind
        self.currency = currency
        self.currentPrice = currentPrice
        self.currentPriceDate = currentPriceDate
        self.isArchived = isArchived
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// "VWCE" se c'è il simbolo, altrimenti il nome: per titoli brevi come "Acquisto VWCE".
    public var shortName: String {
        symbol ?? name
    }
}

public enum AssetDraftError: Error, Equatable {
    case nameEmpty
    case nameTooLong
    /// Il simbolo è obbligatorio come il nome (PIANO-ANAGRAFICA-ASSET, decisione 8).
    case symbolEmpty
    case symbolTooLong
    /// Il prezzo attuale non può essere negativo.
    case priceNegative
}

/// Nome, simbolo e tipo di un asset da creare o modificare (§ 8.9).
public struct AssetDraft: Equatable, Sendable {
    public static let maxNameLength = 60
    public static let maxSymbolLength = 12

    public var name: String
    public var symbol: String?
    public var kind: AssetKind

    public init(name: String, symbol: String? = nil, kind: AssetKind) {
        self.name = name
        self.symbol = symbol
        self.kind = kind
    }

    public var normalizedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Senza spazi e in maiuscolo, come lo scrivono i broker; vuoto diventa `nil`.
    public var normalizedSymbol: String? {
        let trimmed = symbol?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    public func validate() throws {
        guard !normalizedName.isEmpty else { throw AssetDraftError.nameEmpty }
        guard normalizedName.count <= Self.maxNameLength else { throw AssetDraftError.nameTooLong }
        guard let normalizedSymbol else { throw AssetDraftError.symbolEmpty }
        guard normalizedSymbol.count <= Self.maxSymbolLength else { throw AssetDraftError.symbolTooLong }
    }
}

// MARK: Movimenti

/// Acquisto, vendita o carico di un asset già posseduto (§ 6.2).
public enum AssetTradeKind: String, Sendable, CaseIterable, Codable {
    /// Uscita di liquidità dal conto.
    case buy
    /// Entrata di liquidità nel conto.
    case sell
    /// Asset già posseduto: conta per quantità e prezzo medio, non per la liquidità.
    case opening

    /// Variazione della liquidità del conto per un controvalore `amount`.
    public func liquidityChange(amount: Int64) -> Int64 {
        switch self {
        case .buy: -amount
        case .sell: amount
        case .opening: 0
        }
    }
}

public struct AssetTrade: Identifiable, Equatable, Sendable {
    public let id: AssetTradeID
    public let assetID: AssetID
    public var kind: AssetTradeKind
    /// Con 8 decimali (`AssetUnits`), sempre positiva.
    public var quantity: Int64
    /// Controvalore in unità minori, sempre positivo: il denaro che entra o esce dal conto.
    /// La valuta è quella dell'asset.
    public var amount: Int64
    public var date: Day
    public var note: String?
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: AssetTradeID,
        assetID: AssetID,
        kind: AssetTradeKind,
        quantity: Int64,
        amount: Int64,
        date: Day,
        note: String?,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.assetID = assetID
        self.kind = kind
        self.quantity = quantity
        self.amount = amount
        self.date = date
        self.note = note
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Prezzo per unità, in valuta: controvalore ÷ quantità. Non si salva (§ 6.2).
    public var unitPrice: Decimal {
        TradeMath.unitPrice(amount: amount, quantity: quantity)
    }

    /// Ordine in cui i movimenti cambiano la posizione: data, poi creazione, poi id.
    public static func chronologically(_ lhs: AssetTrade, _ rhs: AssetTrade) -> Bool {
        if lhs.date != rhs.date { return lhs.date < rhs.date }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.rawValue.uuidString < rhs.id.rawValue.uuidString
    }
}

public enum AssetTradeError: Error, Equatable {
    case quantityNotPositive
    case amountNotPositive
    case noteTooLong
    /// L'acquisto supera la liquidità del conto (§ 6.2). `available` in unità minori.
    case insufficientLiquidity(available: Int64)
    /// Una vendita supera la quantità posseduta in quel momento. `available` con 8 decimali.
    case insufficientQuantity(available: Int64)
    /// Su un asset archiviato non si compra.
    case assetArchived
}

/// Contenuto di un movimento da creare o modificare, con le regole dell'editor (§ 8.9).
/// L'asset si indica a parte: un movimento non cambia asset.
public struct AssetTradeDraft: Equatable, Sendable {
    public static let maxNoteLength = OperationDraft.maxNoteLength

    public var kind: AssetTradeKind
    public var quantity: Int64
    public var amount: Int64
    public var date: Day
    public var note: String?

    public init(kind: AssetTradeKind, quantity: Int64, amount: Int64, date: Day, note: String? = nil) {
        self.kind = kind
        self.quantity = quantity
        self.amount = amount
        self.date = date
        self.note = note
    }

    public var normalizedNote: String? {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Solo le regole del movimento in sé. Liquidità e quantità posseduta le controlla il repository,
    /// con i dati del conto (§ 6.2).
    public func validate() throws {
        guard quantity > 0 else { throw AssetTradeError.quantityNotPositive }
        guard amount > 0 else { throw AssetTradeError.amountNotPositive }
        guard (normalizedNote?.count ?? 0) <= Self.maxNoteLength else { throw AssetTradeError.noteTooLong }
    }
}

/// Conti tra quantità, prezzi e controvalori.
public enum TradeMath {
    /// Totale di un movimento: quantità × prezzo unitario, al centesimo (§ 8.9). `nil` se fuori scala.
    public static func total(quantity: Int64, unitPrice: Int64) -> Int64? {
        let value = AssetUnits.decimal(quantity) * AssetUnits.decimal(unitPrice)
        return try? MinorUnits.from(DecimalText.rounded(value, scale: 2))
    }

    /// Prezzo unitario in valuta, non arrotondato.
    public static func unitPrice(amount: Int64, quantity: Int64) -> Decimal {
        guard quantity > 0 else { return 0 }
        return MinorUnits.decimal(amount) / AssetUnits.decimal(quantity)
    }

    /// Prezzo unitario con 8 decimali, per precompilare un campo o salvare come prezzo attuale.
    public static func unitPriceUnits(amount: Int64, quantity: Int64) -> Int64 {
        (try? AssetUnits.from(DecimalText.rounded(unitPrice(amount: amount, quantity: quantity), scale: AssetUnits.fractionDigits))) ?? 0
    }
}

// MARK: Posizione

/// Quantità posseduta, costo di carico e realizzato di un asset, con il metodo del costo medio (§ 6.4).
///
/// I valori in valuta restano `Decimal` non arrotondati: si arrotonda solo ciò che si mostra.
public struct AssetPosition: Equatable, Sendable {
    /// Con 8 decimali.
    public private(set) var quantity: Int64 = 0
    /// Costo di carico di ciò che resta, in valuta.
    public private(set) var costBasis: Decimal = 0
    /// Profitto o perdita realizzati con le vendite, in valuta.
    public private(set) var realized: Decimal = 0

    public init() {}

    /// Ripercorre `trades` in ordine cronologico. Lancia `insufficientQuantity` se una vendita supera
    /// la quantità posseduta in quel momento.
    public init(trades: [AssetTrade]) throws {
        for trade in trades.sorted(by: AssetTrade.chronologically) {
            try apply(trade.kind, quantity: trade.quantity, amount: trade.amount)
        }
    }

    public mutating func apply(_ kind: AssetTradeKind, quantity: Int64, amount: Int64) throws {
        guard quantity > 0 else { throw AssetTradeError.quantityNotPositive }
        let value = MinorUnits.decimal(amount)
        switch kind {
        case .buy, .opening:
            self.quantity += quantity
            costBasis += value
        case .sell:
            guard quantity <= self.quantity else {
                throw AssetTradeError.insufficientQuantity(available: self.quantity)
            }
            // Costo di ciò che si vende, in proporzione: è PMC × quantità, senza arrotondare il PMC.
            let soldCost = costBasis * Decimal(quantity) / Decimal(self.quantity)
            realized += value - soldCost
            self.quantity -= quantity
            // Chiusa del tutto: un nuovo acquisto riparte da capo, senza resti di arrotondamento.
            costBasis = self.quantity == 0 ? 0 : costBasis - soldCost
        }
    }

    /// Quote che escono verso un altro conto (PIANO-ASSET § 5): il loro costo di carico le segue, in
    /// proporzione, senza realizzato. Restituisce quel costo, in valuta.
    public mutating func transferOut(_ quantity: Int64) throws -> Decimal {
        guard quantity > 0 else { throw AssetTradeError.quantityNotPositive }
        guard quantity <= self.quantity else {
            throw AssetTradeError.insufficientQuantity(available: self.quantity)
        }
        let cost = costBasis * Decimal(quantity) / Decimal(self.quantity)
        self.quantity -= quantity
        costBasis = self.quantity == 0 ? 0 : costBasis - cost
        return cost
    }

    /// Quote che arrivano da un altro conto con il loro costo di carico: il prezzo medio si conserva.
    public mutating func transferIn(_ quantity: Int64, cost: Decimal) {
        self.quantity += quantity
        costBasis += cost
    }

    public var isOpen: Bool {
        quantity > 0
    }

    /// Prezzo medio di carico per unità, in valuta. `nil` a quantità zero.
    public var averageCost: Decimal? {
        isOpen ? costBasis / AssetUnits.decimal(quantity) : nil
    }

    public var costBasisMinorUnits: Int64 {
        MinorUnits.rounding(costBasis)
    }

    public var realizedMinorUnits: Int64 {
        MinorUnits.rounding(realized)
    }
}

// MARK: Trasferimenti

/// Quote di un asset spostate su un asset di un altro conto (PIANO-ASSET § 5, migrazione `v4`).
/// Non è denaro: non cambia la liquidità né i totali del mese. Il costo che si sposta non si salva,
/// si ricava ripercorrendo i movimenti (`AssetPortfolio`).
public struct AssetTransfer: Identifiable, Equatable, Sendable {
    public let id: AssetTransferID
    public let fromAssetID: AssetID
    public let toAssetID: AssetID
    /// Con 8 decimali, sempre positiva.
    public var quantity: Int64
    public var date: Day
    public var note: String?
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: AssetTransferID,
        fromAssetID: AssetID,
        toAssetID: AssetID,
        quantity: Int64,
        date: Day,
        note: String?,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.fromAssetID = fromAssetID
        self.toAssetID = toAssetID
        self.quantity = quantity
        self.date = date
        self.note = note
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public enum AssetTransferError: Error, Equatable {
    /// Origine e destinazione sono nello stesso conto: non c'è nulla da spostare.
    case sameAccount
    case currencyMismatch
    /// Le quote passano solo tra posizioni dello stesso strumento (PIANO-ANAGRAFICA-ASSET § 2.6).
    case differentInstrument
}

/// Quantità, data e nota di un trasferimento da creare o modificare (PIANO-ASSET § 5.4). Gli asset
/// si indicano a parte e non cambiano in modifica.
public struct AssetTransferDraft: Equatable, Sendable {
    public static let maxNoteLength = OperationDraft.maxNoteLength

    public var quantity: Int64
    public var date: Day
    public var note: String?

    public init(quantity: Int64, date: Day, note: String? = nil) {
        self.quantity = quantity
        self.date = date
        self.note = note
    }

    public var normalizedNote: String? {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    public func validate() throws {
        guard quantity > 0 else { throw AssetTradeError.quantityNotPositive }
        guard (normalizedNote?.count ?? 0) <= Self.maxNoteLength else { throw AssetTradeError.noteTooLong }
    }
}

/// Dove arrivano le quote: un asset esistente di un altro conto, o uno nuovo, copia dell'origine.
public enum AssetTransferDestination: Equatable, Sendable {
    case existing(AssetID)
    case newAsset(in: AccountID)
}

/// Riga di un elenco: il trasferimento con i due asset e i due conti.
public struct AssetTransferListItem: Identifiable, Equatable, Sendable {
    public let transfer: AssetTransfer
    public let fromAsset: Asset
    public let toAsset: Asset
    public let fromAccountName: String
    public let toAccountName: String

    public init(transfer: AssetTransfer, fromAsset: Asset, toAsset: Asset, fromAccountName: String, toAccountName: String) {
        self.transfer = transfer
        self.fromAsset = fromAsset
        self.toAsset = toAsset
        self.fromAccountName = fromAccountName
        self.toAccountName = toAccountName
    }

    public var id: AssetTransferID { transfer.id }

    /// "Broker → Wallet".
    public var accountsTitle: String {
        "\(fromAccountName) → \(toAccountName)"
    }
}

/// Posizioni di tutti gli asset, ripercorrendo insieme movimenti e trasferimenti in ordine di data,
/// creazione e id (PIANO-ASSET § 5.2): un trasferimento porta con sé il costo di carico che le quote
/// hanno in quel momento nell'origine.
public struct AssetPortfolio: Equatable, Sendable {
    public private(set) var positions: [AssetID: AssetPosition] = [:]

    /// Lancia `insufficientQuantity` se una vendita o un trasferimento supera le quote possedute
    /// in quel momento.
    public init(trades: [AssetTrade], transfers: [AssetTransfer]) throws {
        enum Event {
            case trade(AssetTrade)
            case transfer(AssetTransfer)

            var key: (Day, Date, String) {
                switch self {
                case .trade(let trade): (trade.date, trade.createdAt, trade.id.rawValue.uuidString)
                case .transfer(let transfer): (transfer.date, transfer.createdAt, transfer.id.rawValue.uuidString)
                }
            }
        }
        let events = (trades.map(Event.trade) + transfers.map(Event.transfer)).sorted { lhs, rhs in
            let (lDay, lDate, lID) = lhs.key
            let (rDay, rDate, rID) = rhs.key
            if lDay != rDay { return lDay < rDay }
            if lDate != rDate { return lDate < rDate }
            return lID < rID
        }
        for event in events {
            switch event {
            case .trade(let trade):
                try positions[trade.assetID, default: AssetPosition()]
                    .apply(trade.kind, quantity: trade.quantity, amount: trade.amount)
            case .transfer(let transfer):
                let cost = try positions[transfer.fromAssetID, default: AssetPosition()].transferOut(transfer.quantity)
                positions[transfer.toAssetID, default: AssetPosition()].transferIn(transfer.quantity, cost: cost)
            }
        }
    }

    public func position(of asset: AssetID) -> AssetPosition {
        positions[asset] ?? AssetPosition()
    }
}

/// Un asset con la sua posizione e i valori da mostrare (§ 6.4, § 8.9).
public struct AssetHolding: Identifiable, Equatable, Sendable {
    public let asset: Asset
    public let position: AssetPosition
    public let accountName: String

    public init(asset: Asset, position: AssetPosition, accountName: String) {
        self.asset = asset
        self.position = position
        self.accountName = accountName
    }

    public var id: AssetID { asset.id }

    public var hasPrice: Bool {
        asset.currentPrice != nil
    }

    /// Quantità × prezzo attuale, in unità minori. Senza prezzo vale il costo di carico.
    public var value: Int64 {
        guard let price = asset.currentPrice else { return position.costBasisMinorUnits }
        return MinorUnits.rounding(AssetUnits.decimal(position.quantity) * AssetUnits.decimal(price))
    }

    /// Valore − costo di carico, in unità minori. `nil` senza prezzo o a quantità zero.
    public var unrealized: Int64? {
        guard hasPrice, position.isOpen else { return nil }
        return value - position.costBasisMinorUnits
    }

    /// Profitto o perdita non realizzati sul costo di carico: 0,064 per +6,4 %. `nil` se non si può calcolare.
    public var unrealizedFraction: Decimal? {
        guard let unrealized, position.costBasis > 0 else { return nil }
        return MinorUnits.decimal(unrealized) / position.costBasis
    }
}

/// Riga di un elenco: il movimento con l'asset e il conto (§ 8.9).
public struct AssetTradeListItem: Identifiable, Equatable, Sendable {
    public let trade: AssetTrade
    public let asset: Asset
    public let accountName: String

    public init(trade: AssetTrade, asset: Asset, accountName: String) {
        self.trade = trade
        self.asset = asset
        self.accountName = accountName
    }

    public var id: AssetTradeID { trade.id }

    /// Importo con il segno della liquidità: "−" per l'acquisto, "+" per la vendita, 0 per un carico.
    public var signedAmount: Int64 {
        trade.kind.liquidityChange(amount: trade.amount)
    }
}
