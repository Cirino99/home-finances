import Core
import SwiftUI

/// Simbolo bianco su un cerchio colorato: l'icona di righe, testate e griglie (PIANO-GRAFICA § 2.3).
/// Le icone dei movimenti sono suoi casi, così restano tutte della stessa misura e dello stesso stile.
public struct CircleIcon: View {
    private let symbol: String
    private let color: Color
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 34

    public init(symbol: String, color: Color) {
        self.symbol = symbol
        self.color = color
    }

    public var body: some View {
        Image(systemName: symbol)
            .font(.body)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Icona di una categoria su sfondo del suo colore.
public struct CategoryIcon: View {
    private let symbol: String
    private let color: CategoryColor

    public init(symbol: String, color: CategoryColor) {
        self.symbol = symbol
        self.color = color
    }

    public var body: some View {
        CircleIcon(symbol: symbol, color: color.color)
    }
}

/// Icona dei trasferimenti di denaro tra conti (§ 8.8).
public struct TransferIcon: View {
    public init() {}

    public var body: some View {
        CircleIcon(symbol: "arrow.left.arrow.right", color: .transfer)
    }
}

/// Icona di un asset, con il simbolo del suo tipo (§ 8.9).
public struct AssetIcon: View {
    private let kind: AssetKind

    public init(kind: AssetKind) {
        self.kind = kind
    }

    public var body: some View {
        CircleIcon(symbol: kind.symbolName, color: .investment)
    }
}

/// Icona di un acquisto, di una vendita o di un asset già posseduto: un simbolo per ciascuno (PIANO-GRAFICA § 2.3).
public struct AssetTradeIcon: View {
    private let kind: AssetTradeKind

    public init(kind: AssetTradeKind) {
        self.kind = kind
    }

    public var body: some View {
        CircleIcon(symbol: kind.symbolName, color: .investment)
    }
}

/// Icona dei trasferimenti di asset tra conti: diversa da quella del denaro anche nel simbolo,
/// non solo nel colore (PIANO-GRAFICA § 2.3).
public struct AssetTransferIcon: View {
    public init() {}

    public var body: some View {
        CircleIcon(symbol: "arrow.left.arrow.right.square", color: .investment)
    }
}
