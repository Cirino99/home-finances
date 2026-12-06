import Foundation

// Anagrafica degli asset (PIANO-ANAGRAFICA-ASSET.md). Lo strumento è uno solo per tutta l'app; la posizione
// in un conto resta `Asset`, e i movimenti restano legati alla posizione.

public typealias InstrumentID = EntityID<Instrument>

/// Uno strumento dell'anagrafica: VWCE, BTC. Nome, simbolo e tipo valgono per tutti i conti che lo hanno.
public struct Instrument: Identifiable, Equatable, Sendable {
    public let id: InstrumentID
    public var name: String
    /// Ticker. Obbligatorio per gli strumenti nuovi e modificati; può mancare solo in quelli nati da asset
    /// senza simbolo di prima della `v5`. Nome e simbolo insieme sono unici, senza distinguere maiuscole e minuscole.
    public var symbol: String?
    public var kind: AssetKind
    /// Quella dell'app (§ 6.1).
    public var currency: String
    /// Non compare più tra gli strumenti proposti per un acquisto.
    public var isArchived: Bool
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: InstrumentID,
        name: String,
        symbol: String?,
        kind: AssetKind,
        currency: String,
        isArchived: Bool,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.kind = kind
        self.currency = currency
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// "VWCE" se c'è il simbolo, altrimenti il nome.
    public var shortName: String {
        symbol ?? name
    }
}

/// Nome, simbolo e tipo di uno strumento da creare o modificare: sono i campi che oggi ha `AssetDraft`,
/// che nello step 2 passa allo strumento.
public typealias InstrumentDraft = AssetDraft

public enum InstrumentError: Error, Equatable {
    /// Un altro strumento ha già lo stesso nome e lo stesso simbolo.
    case alreadyExists(InstrumentID)
    /// Uno strumento archiviato non si può comprare.
    case archived
    /// Lo strumento ha una valuta diversa da quella del conto.
    case currencyMismatch
}

// MARK: Prezzi

/// Da dove viene un prezzo dello storico (PIANO-ANAGRAFICA-ASSET § 2.4).
public enum InstrumentPriceSource: String, Sendable, Codable {
    /// Inserito a mano: ha la precedenza su un movimento dello stesso giorno.
    case manual
    /// Il prezzo di un acquisto o di una vendita di quel giorno.
    case trade
}

/// Un prezzo dello storico: uno per giorno per ogni strumento.
public struct InstrumentPrice: Equatable, Sendable {
    public let instrumentID: InstrumentID
    public let date: Day
    /// Per unità, con 8 decimali (`AssetUnits`).
    public let price: Int64
    public let source: InstrumentPriceSource
    public let updatedAt: Date

    public init(instrumentID: InstrumentID, date: Day, price: Int64, source: InstrumentPriceSource, updatedAt: Date) {
        self.instrumentID = instrumentID
        self.date = date
        self.price = price
        self.source = source
        self.updatedAt = updatedAt
    }
}

/// Le regole dei prezzi (PIANO-ANAGRAFICA-ASSET § 2.4), separate dal database per poterle provare da sole.
public enum InstrumentPricing {
    /// Il prezzo attuale: l'ultimo per data. `nil` se lo storico è vuoto.
    public static func current(of prices: [InstrumentPrice]) -> InstrumentPrice? {
        prices.max { $0.date < $1.date }
    }

    /// Il prezzo di un giorno: quello manuale se c'è, altrimenti quello dell'ultimo acquisto o vendita
    /// del giorno, di qualunque conto. I carichi di asset già posseduti non sono un prezzo di mercato.
    /// `nil` se quel giorno non ha né l'uno né gli altri.
    public static func price(on day: Day, manual: Int64?, trades: [AssetTrade]) -> (price: Int64, source: InstrumentPriceSource)? {
        if let manual {
            return (manual, .manual)
        }
        let latest = trades
            .filter { $0.date == day && $0.kind != .opening }
            .max(by: AssetTrade.chronologically)
        guard let latest else { return nil }
        return (TradeMath.unitPriceUnits(amount: latest.amount, quantity: latest.quantity), .trade)
    }
}

// MARK: Anagrafica

/// Uno strumento con il suo prezzo attuale e le posizioni di tutti i conti messe insieme: una riga
/// dell'anagrafica (PIANO-ANAGRAFICA-ASSET § 2.5). Il prezzo medio di ogni conto resta nella sua posizione.
public struct InstrumentSummary: Identifiable, Equatable, Sendable {
    public let instrument: Instrument
    public let currentPrice: InstrumentPrice?
    /// Quote possedute su tutti i conti, con 8 decimali.
    public let quantity: Int64
    /// Costo di carico di tutte le quote possedute, in valuta.
    public let costBasis: Decimal
    /// Conti con una posizione aperta.
    public let openPositionCount: Int

    public init(instrument: Instrument, currentPrice: InstrumentPrice?, positions: [AssetPosition]) {
        self.instrument = instrument
        self.currentPrice = currentPrice
        quantity = positions.reduce(0) { $0 + $1.quantity }
        costBasis = positions.reduce(0) { $0 + $1.costBasis }
        openPositionCount = positions.filter(\.isOpen).count
    }

    public var id: InstrumentID { instrument.id }

    public var isOpen: Bool {
        quantity > 0
    }

    public var costBasisMinorUnits: Int64 {
        MinorUnits.rounding(costBasis)
    }

    /// Quantità × prezzo attuale, in unità minori. Senza prezzo vale il costo di carico, come per una posizione.
    public var value: Int64 {
        guard let currentPrice else { return costBasisMinorUnits }
        return MinorUnits.rounding(AssetUnits.decimal(quantity) * AssetUnits.decimal(currentPrice.price))
    }

    /// Valore − costo di carico. `nil` senza prezzo o senza quote.
    public var unrealized: Int64? {
        guard currentPrice != nil, isOpen else { return nil }
        return value - costBasisMinorUnits
    }

    /// Profitto o perdita non realizzati sul costo di carico: 0,064 per +6,4 %.
    public var unrealizedFraction: Decimal? {
        guard let unrealized, costBasis > 0 else { return nil }
        return MinorUnits.decimal(unrealized) / costBasis
    }
}
