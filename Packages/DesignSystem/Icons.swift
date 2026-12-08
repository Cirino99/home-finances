import Core
import SwiftUI

/// Simbolo su un cerchio tinto: l'icona di righe, testate e griglie (PIANO-GRAFICA § 2.3).
/// Le icone dei movimenti sono suoi casi, così restano tutte della stessa misura e dello stesso stile.
///
/// Fondo molto chiaro e simbolo molto scuro della stessa tinta, al contrario in modalità scura
/// (MIGLIORIE-GRAFICHE G5): il bianco sul colore pieno non si leggeva con giallo, menta o turchese.
/// Con "Aumenta contrasto" la distanza tra fondo e simbolo cresce ancora.
public struct CircleIcon: View {
    private let symbol: String
    private let color: Color
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 34
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    public init(symbol: String, color: Color) {
        self.symbol = symbol
        self.color = color
    }

    public var body: some View {
        Image(systemName: symbol)
            .font(.body)
            .foregroundStyle(symbolColor)
            .frame(width: size, height: size)
            .background(fillColor, in: Circle())
            .accessibilityHidden(true)
    }

    private var isDark: Bool { colorScheme == .dark }
    private var isHighContrast: Bool { contrast == .increased }

    /// Verso il nero in chiaro, verso il bianco in scuro: almeno 4,5:1 sul fondo con ogni colore delle categorie.
    private var symbolColor: Color {
        color.mix(with: isDark ? .white : .black, by: isHighContrast ? 0.7 : 0.55)
    }

    /// Verso il bianco in chiaro, verso il nero in scuro, ma ancora distinguibile dallo sfondo della riga.
    private var fillColor: Color {
        if isDark {
            color.mix(with: .black, by: isHighContrast ? 0.75 : 0.62)
        } else {
            color.mix(with: .white, by: isHighContrast ? 0.86 : 0.78)
        }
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
