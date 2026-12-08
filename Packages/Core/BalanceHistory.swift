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

/// La liquidità di un conto nel tempo (M5): un passo per ogni movimento che la cambia, dal più vecchio, nello stesso
/// ordine degli elenchi (data, creazione, id). Acquisti e vendite di asset la cambiano; carichi di asset già
/// posseduti e trasferimenti di quote no (§ 6.4). Il valore degli asset non c'è: lo aggiunge C2 con i prezzi.
public struct BalanceHistory: Equatable, Sendable {
    public let initialBalance: Int64
    public let steps: [BalanceStep]
    private let byMovement: [MovementID: Int64]

    public init(initialBalance: Int64, steps: [BalanceStep]) {
        self.initialBalance = initialBalance
        self.steps = steps
        byMovement = Dictionary(steps.map { ($0.movement, $0.balance) }, uniquingKeysWith: { _, last in last })
    }

    public static func == (lhs: BalanceHistory, rhs: BalanceHistory) -> Bool {
        lhs.initialBalance == rhs.initialBalance && lhs.steps == rhs.steps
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
