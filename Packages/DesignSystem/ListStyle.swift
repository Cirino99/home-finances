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
