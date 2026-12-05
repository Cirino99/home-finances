import Core
import SwiftUI

/// Nome e simbolo di ogni tipo di asset (§ 8.9).
public extension AssetKind {
    var title: LocalizedStringResource {
        switch self {
        case .stock: "Azioni"
        case .etf: "ETF"
        case .bond: "Obbligazioni"
        case .crypto: "Criptovalute"
        case .commodity: "Materie prime"
        case .other: "Altro"
        }
    }

    var symbolName: String {
        switch self {
        case .stock: "chart.bar.xaxis"
        case .etf: "square.grid.3x3.square"
        case .bond: "doc.text"
        case .crypto: "bitcoinsign.circle"
        case .commodity: "cube"
        case .other: "circle.hexagongrid"
        }
    }
}

/// Nome di ogni tipo di movimento, per titoli e voci di menu (§ 8.9).
public extension AssetTradeKind {
    var title: LocalizedStringResource {
        switch self {
        case .buy: "Acquisto"
        case .sell: "Vendita"
        case .opening: "Asset già posseduto"
        }
    }
}

/// Icona di un asset, sul colore degli investimenti: come `CategoryIcon` per le categorie.
public struct AssetIcon: View {
    private let kind: AssetKind
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 34

    public init(kind: AssetKind) {
        self.kind = kind
    }

    public var body: some View {
        Image(systemName: kind.symbolName)
            .font(.body)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color.investment, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Icona di acquisti e vendite negli elenchi dei movimenti (§ 8.9).
public struct AssetTradeIcon: View {
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 34

    public init() {}

    public var body: some View {
        Image(systemName: "chart.line.uptrend.xyaxis")
            .font(.body)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color.investment, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Campo numerico di una riga di modulo: quantità e prezzi con fino a 8 decimali (§ 8.9).
/// L'etichetta resta a sinistra, il valore a destra.
public struct DecimalField: View {
    private let title: LocalizedStringKey
    @Binding private var text: String
    private let prompt: String

    public init(_ title: LocalizedStringKey, text: Binding<String>, prompt: String = "0") {
        self.title = title
        _text = text
        self.prompt = prompt
    }

    public var body: some View {
        LabeledContent(title) {
            TextField(title, text: $text, prompt: Text(verbatim: prompt))
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .labelsHidden()
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
        }
    }
}

/// Profitto o perdita con segno e colore, e la percentuale se c'è (§ 8.9). Il segno resta anche
/// per chi non distingue i colori (§ 9).
public struct ProfitText: View {
    private let amount: Int64
    private let fraction: Decimal?
    private let currency: String

    public init(amount: Int64, fraction: Decimal?, currency: String) {
        self.amount = amount
        self.fraction = fraction
        self.currency = currency
    }

    public var body: some View {
        Text(verbatim: text)
            .monospacedDigit()
            .foregroundStyle(amount > 0 ? Color.income : amount < 0 ? Color.expense : Color.secondary)
    }

    private var text: String {
        let money = MoneyFormat.string(minorUnits: amount, currency: currency, signed: amount != 0)
        guard let fraction else { return money }
        let percent = fraction.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false)))
        return "\(money) (\(percent))"
    }
}
