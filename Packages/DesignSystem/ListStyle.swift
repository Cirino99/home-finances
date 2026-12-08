import SwiftUI

public extension View {
    /// Stile unico degli elenchi (PIANO-GRAFICA § 2.1). Su Mac `.inset` ovunque: lo stile sidebar resta alla
    /// sola sidebar dei tab, come chiedono le HIG. Su iPhone e iPad resta lo stile di sistema.
    func appListStyle() -> some View {
        #if os(macOS)
        listStyle(.inset)
        #else
        self
        #endif
    }
}

/// Misura minima dei fogli su Mac (PIANO-GRAFICA § 2.6): due sole, così passando da un editor all'altro
/// la finestra del foglio non cambia dimensione a ogni apertura. Su iPhone e iPad decide il sistema.
public enum SheetSize {
    /// Gli editor e i moduli con più sezioni.
    case form
    /// I moduli di poche righe, come il prezzo di un asset o le opzioni di export.
    case compact
}

public extension View {
    @ViewBuilder
    func sheetFrame(_ size: SheetSize = .form) -> some View {
        #if os(macOS)
        switch size {
        case .form: frame(minWidth: 460, minHeight: 560)
        case .compact: frame(minWidth: 420, minHeight: 320)
        }
        #else
        self
        #endif
    }
}

/// Misure comuni dei dettagli disegnati a mano (PIANO-GRAFICA § 2.7): un solo valore per ruolo,
/// invece di numeri ripetuti nei file.
public enum DesignMetrics {
    /// Angoli di tooltip e caselle selezionabili, come la griglia delle categorie e delle icone.
    public static let cornerRadius: CGFloat = 10
    /// Angoli dei pulsanti d'azione (`ActionButton`).
    public static let buttonCornerRadius: CGFloat = 16
    /// Altezza dei grafici dello Storico.
    public static let chartHeight: CGFloat = 220
}

/// Simbolo grande in cima alle schermate a tutto schermo: blocco, onboarding, scelta della valuta.
/// La stessa misura ovunque, che cresce con il Dynamic Type.
public struct HeroSymbol: View {
    private let systemName: String
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 64

    public init(_ systemName: String) {
        self.systemName = systemName
    }

    public var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size))
            .foregroundStyle(.tint)
            .accessibilityHidden(true)
    }
}

public extension View {
    /// Su Mac lo stile sidebar, eccezione a `appListStyle()` (PIANO-GRAFICA § 2.1): con `.inset` il Mac a volte non
    /// misura le righe e le lascia tutte all'altezza minima. Succedeva nelle colonne affiancate di Storico e Conti,
    /// aprendo Conti dopo uno sheet in Home, e nella Home stessa al primo avvio, quando le sezioni arrivano dopo
    /// il primo disegno (MIGLIORIE-GRAFICHE G2). Su iPhone e iPad resta lo stile di sistema.
    func splitListStyle() -> some View {
        #if os(macOS)
        listStyle(.sidebar)
        #else
        self
        #endif
    }
}
