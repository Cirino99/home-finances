import Core
import SwiftUI

public extension CategoryColor {
    var color: Color {
        switch self {
        case .gray: .gray
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .brown: .brown
        }
    }
}

public extension CategoryTotal {
    /// Il colore della categoria; quello degli investimenti per acquisti e vendite di asset.
    var color: Color {
        category?.color.color ?? .investment
    }
}

public extension OperationKind {
    /// Colore degli importi. Mai da solo: il segno è sempre presente (§ 9).
    var color: Color {
        self == .income ? .income : .expense
    }
}

/// Riga di un'operazione negli elenchi (§ 8.2).
public struct OperationRow: View {
    private let item: OperationListItem
    private let today: Day

    /// `today` per la data relativa: "Oggi", "Ieri", "12 ott".
    public init(item: OperationListItem, today: Day) {
        self.item = item
        self.today = today
    }

    public var body: some View {
        let operation = item.operation
        MovementRowLayout(
            title: item.category.name,
            subtitle: operation.note,
            value: MoneyFormat.string(amount: operation.amount, kind: operation.kind, currency: operation.currency),
            valueColor: operation.kind.color,
            detail: DayFormat.relative(operation.date, today: today),
            accessibilityLabel: accessibilityText
        ) {
            CategoryIcon(symbol: item.category.symbol, color: item.category.color)
        }
    }

    /// "Uscita, 45,20 €, Spesa, Oggi" (§ 9). L'importo senza segno: il tipo lo dice già a parole.
    private var accessibilityText: String {
        let operation = item.operation
        let parts: [String?] = [
            operation.kind == .income ? String(localized: "Entrata") : String(localized: "Uscita"),
            MoneyFormat.string(minorUnits: operation.amount, currency: operation.currency),
            item.category.name,
            DayFormat.relative(operation.date, today: today),
            operation.note,
        ]
        return parts.compactMap(\.self).joined(separator: ", ")
    }
}
