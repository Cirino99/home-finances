/// Media e variazione del confronto, uguali per Home e Statistiche (MIGLIORIE-GRAFICHE G2, S2, S3; regole in
/// `docs/CONFRONTO-MEDIA.md`). Una sola lettura dà i totali per categoria sommati su tutti i periodi di
/// riferimento; da lì si ottengono le medie.
public struct ComparisonTotals: Equatable, Sendable {
    public let comparison: PeriodComparison
    /// Come li dà `observeCategoryTotals(in: comparison.ranges)`.
    public let sums: [CategoryTotal]

    public init(comparison: PeriodComparison, sums: [CategoryTotal]) {
        self.comparison = comparison
        self.sums = sums
    }

    /// La media di un tipo, con o senza investimenti (S4): lo stesso criterio va usato per il periodo mostrato.
    public func average(of kind: OperationKind, includingInvestments: Bool) -> Int64 {
        let sum = sums
            .filter { $0.kind == kind && (includingInvestments || !$0.isInvestment) }
            .reduce(0) { $0 + $1.amount }
        return comparison.average(of: sum)
    }

    /// La media di una categoria: 0 nei periodi in cui non c'è.
    public func average(of row: CategoryTotal) -> Int64 {
        comparison.average(of: sums.first { $0.id == row.id }?.amount ?? 0)
    }

    /// Variazione del totale di un tipo; `nil` se non c'è nulla né ora né prima.
    public func change(of total: Int64, kind: OperationKind, includingInvestments: Bool) -> PercentChange? {
        PercentChange(current: total, previous: average(of: kind, includingInvestments: includingInvestments))
    }

    /// Variazione di una categoria: "nuova" se la sua media è 0.
    public func change(of row: CategoryTotal) -> PercentChange? {
        PercentChange(current: row.amount, previous: average(of: row))
    }
}
