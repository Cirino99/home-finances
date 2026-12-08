import Foundation

/// Il saldo di un conto dopo un suo movimento (MIGLIORIE-GRAFICHE M5), come in un estratto conto.
public struct BalanceStep: Equatable, Sendable {
    public let movement: MovementID
    public let date: Day
    /// Saldo iniziale più tutti i movimenti fino a questo compreso.
    public let balance: Int64

    public init(movement: MovementID, date: Day, balance: Int64) {
        self.movement = movement
        self.date = date
        self.balance = balance
    }
}

/// La liquidità di un conto, o di tutti, nel tempo (M5): un passo per ogni movimento che la cambia, dal più vecchio,
/// nello stesso ordine degli elenchi (data, creazione, id). Acquisti e vendite di asset la cambiano; carichi di asset
/// già posseduti e trasferimenti di quote no (§ 6.4). Con `assets` anche il valore degli asset a fine mese (C2).
public struct BalanceHistory: Equatable, Sendable {
    public let initialBalance: Int64
    public let steps: [BalanceStep]
    /// Gli asset del conto, o di tutti i conti, con movimenti e prezzi (MIGLIORIE-GRAFICHE C2).
    public let assets: AssetValuation
    private let byMovement: [MovementID: Int64]

    public init(initialBalance: Int64, steps: [BalanceStep], assets: AssetValuation = .empty) {
        self.initialBalance = initialBalance
        self.steps = steps
        self.assets = assets
        byMovement = Dictionary(steps.map { ($0.movement, $0.balance) }, uniquingKeysWith: { _, last in last })
    }

    public static func == (lhs: BalanceHistory, rhs: BalanceHistory) -> Bool {
        lhs.initialBalance == rhs.initialBalance && lhs.steps == rhs.steps && lhs.assets == rhs.assets
    }

    /// La colonna Saldo: il saldo subito dopo `movement`; `nil` per un movimento che non cambia la liquidità.
    public func balance(after movement: MovementID) -> Int64? {
        byMovement[movement]
    }

    /// Il saldo alla fine di `day` compreso.
    public func balance(atEndOf day: Day) -> Int64 {
        steps.last { $0.date <= day }?.balance ?? initialBalance
    }

    /// Il saldo a fine mese degli ultimi `count` mesi fino a `month` compreso, dal più vecchio: i punti del grafico.
    /// Un mese senza movimenti ripete il saldo di prima.
    public func monthEndBalances(count: Int, through month: YearMonth) -> [MonthBalance] {
        var months: [YearMonth] = []
        var next: YearMonth? = month
        while let candidate = next, months.count < count {
            months.append(candidate)
            next = candidate.previous
        }
        return months.reversed().map { MonthBalance(month: $0, balance: balance(atEndOf: $0.lastDay)) }
    }

    /// Liquidità e valore degli asset a fine mese degli ultimi `count` mesi fino a `month` compreso, dal più vecchio
    /// (MIGLIORIE-GRAFICHE C2).
    public func monthEndNetWorth(count: Int, through month: YearMonth) -> [MonthNetWorth] {
        monthEndBalances(count: count, through: month).map { point in
            let valuation = assets.value(atEndOf: point.month.lastDay)
            return MonthNetWorth(
                month: point.month,
                liquidity: point.balance,
                investments: valuation.value,
                costValuedAssets: valuation.costValuedAssets,
                openingPricedAssets: valuation.openingPricedAssets
            )
        }
    }

    /// I punti degli ultimi `count` mesi e quanto è cambiato il patrimonio da prima del primo: "+1.840 € in 6 mesi".
    public func netWorthTrend(months count: Int, through month: YearMonth) -> NetWorthTrend {
        let values = monthEndNetWorth(count: count + 1, through: month)
        let points = Array(values.dropFirst())
        let change = (points.last?.total ?? 0) - (values.first?.total ?? 0)
        return NetWorthTrend(points: points, change: change)
    }
}

/// Il patrimonio alla fine di un mese: liquidità e asset (MIGLIORIE-GRAFICHE C2).
public struct MonthNetWorth: Equatable, Sendable, Identifiable {
    public let month: YearMonth
    public let liquidity: Int64
    public let investments: Int64
    /// Asset senza nessun prezzo registrato: valgono il loro costo di carico.
    public let costValuedAssets: Int
    /// Asset già posseduti registrati dopo questo mese: valgono il prezzo del giorno del carico (o il primo dopo).
    public let openingPricedAssets: Int

    public var id: YearMonth { month }

    public var total: Int64 {
        liquidity + investments
    }

    public init(
        month: YearMonth,
        liquidity: Int64,
        investments: Int64,
        costValuedAssets: Int = 0,
        openingPricedAssets: Int = 0
    ) {
        self.month = month
        self.liquidity = liquidity
        self.investments = investments
        self.costValuedAssets = costValuedAssets
        self.openingPricedAssets = openingPricedAssets
    }
}

/// I punti del grafico del patrimonio e la variazione sul periodo.
public struct NetWorthTrend: Equatable, Sendable {
    public let points: [MonthNetWorth]
    /// Patrimonio alla fine dell'ultimo mese meno quello alla fine del mese prima del primo.
    public let change: Int64

    public init(points: [MonthNetWorth], change: Int64) {
        self.points = points
        self.change = change
    }
}

/// Il valore degli asset a una data (MIGLIORIE-GRAFICHE C2): le quote di quel giorno, ripercorrendo acquisti,
/// vendite e trasferimenti, per l'ultimo prezzo noto fino a quel giorno.
///
/// Gli asset già posseduti (carichi) contano da sempre, come il saldo iniziale di un conto: registrarli non è un
/// guadagno, e il patrimonio non deve saltare il giorno del carico. Prima della data del carico valgono il prezzo
/// di quel giorno, o il primo registrato dopo; il prezzo medio del carico serve solo al profitto dell'asset.
/// Un asset senza nessun prezzo vale il suo costo di carico.
public struct AssetValuation: Equatable, Sendable {
    /// Tutti i movimenti degli asset, anche di altri conti: un trasferimento di quote porta il suo costo.
    public let trades: [AssetTrade]
    public let transfers: [AssetTransfer]
    /// Gli asset da valutare, con il loro strumento: quelli del conto, o tutti.
    public let assets: [AssetID: InstrumentID]
    /// I prezzi di ogni strumento, dal più vecchio.
    public let prices: [InstrumentID: [InstrumentPrice]]

    public static let empty = AssetValuation(trades: [], transfers: [], assets: [:], prices: [:])

    public init(
        trades: [AssetTrade],
        transfers: [AssetTransfer],
        assets: [AssetID: InstrumentID],
        prices: [InstrumentID: [InstrumentPrice]]
    ) {
        self.trades = trades
        self.transfers = transfers
        self.assets = assets
        self.prices = prices.mapValues { list in list.sorted { $0.date < $1.date } }
    }

    /// Il valore alla fine di `day`, quanti asset valevano il costo di carico e quanti il prezzo del giorno del carico.
    public func value(atEndOf day: Day) -> (value: Int64, costValuedAssets: Int, openingPricedAssets: Int) {
        guard !assets.isEmpty else { return (0, 0, 0) }
        // I carichi ci sono anche prima della loro data. Il primo giorno di carico ancora da venire, per asset.
        var laterOpenings: [AssetID: Day] = [:]
        for trade in trades where trade.kind == .opening && trade.date > day {
            laterOpenings[trade.assetID] = min(laterOpenings[trade.assetID] ?? trade.date, trade.date)
        }
        // I movimenti sono già stati controllati scrivendoli: un errore qui vuol dire dati incoerenti, e allora
        // gli asset non si contano piuttosto che mostrare un valore sbagliato. Anticipare un carico aggiunge quote,
        // quindi non può far fallire una vendita.
        guard let portfolio = try? AssetPortfolio(
            trades: trades.filter { $0.date <= day || $0.kind == .opening },
            transfers: transfers.filter { $0.date <= day }
        ) else { return (0, 0, 0) }
        // Arrotondato asset per asset, come `AssetHolding.value`: l'ultimo punto torna con il valore in testata.
        var total: Int64 = 0
        var costValued = 0
        var openingPriced = 0
        for (asset, instrument) in assets {
            let position = portfolio.position(of: asset)
            guard position.isOpen else { continue }
            let history = prices[instrument] ?? []
            if let price = history.last(where: { $0.date <= day }) {
                total += Self.value(position, price: price.price)
            } else if let opening = laterOpenings[asset], let price = history.first(where: { $0.date >= opening }) {
                total += Self.value(position, price: price.price)
                openingPriced += 1
            } else {
                total += position.costBasisMinorUnits
                costValued += 1
            }
        }
        return (total, costValued, openingPriced)
    }

    private static func value(_ position: AssetPosition, price: Int64) -> Int64 {
        MinorUnits.rounding(AssetUnits.decimal(position.quantity) * AssetUnits.decimal(price))
    }
}

/// Il saldo di un conto alla fine di un mese.
public struct MonthBalance: Equatable, Sendable, Identifiable {
    public let month: YearMonth
    public let balance: Int64

    public var id: YearMonth { month }

    public init(month: YearMonth, balance: Int64) {
        self.month = month
        self.balance = balance
    }
}
