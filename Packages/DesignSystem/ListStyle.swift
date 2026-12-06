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
