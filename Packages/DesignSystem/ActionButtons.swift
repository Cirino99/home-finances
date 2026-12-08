import SwiftUI

/// Riga di pulsanti d'azione in una sezione di `List`, come Compra/Vendi nel dettaglio asset
/// (PIANO-GRAFICA § 2.2). In orizzontale finché ci stanno, altrimenti in colonna.
/// Senza sfondo della riga: i pulsanti si allineano ai bordi delle sezioni. Stile `.bordered` e non vetro:
/// Liquid Glass è per barre e controlli sopra il contenuto, non dentro un elenco (MIGLIORIE-GRAFICHE G1, § 5).
public struct ActionButtonRow<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        // `fixedSize` in verticale: la riga è alta quanto il pulsante più alto, e gli altri lo seguono
        // con `maxHeight: .infinity`. Così hanno tutti la stessa forma.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { content }
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) { content }
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.bordered)
        // Con icona e testo su due righe una capsula diventa un ovale: meglio un rettangolo arrotondato.
        // Raggio esplicito: senza, su iOS 26 gli angoli verso il bordo dello schermo seguono quelli del
        // contenitore e diventano più ampi degli altri, quindi i pulsanti esterni hanno un'altra forma.
        .buttonBorderShape(.roundedRectangle(radius: DesignMetrics.buttonCornerRadius))
        #if os(iOS)
        // La riga di un elenco a sezioni viene ritagliata con gli angoli della sezione (circa 26 pt), più ampi
        // di quelli dei pulsanti (16 pt): con i pulsanti a filo del bordo, il ritaglio ne tagliava gli angoli
        // esterni. Con 12 pt sopra e sotto gli angoli dei pulsanti restano dentro la curva della sezione.
        .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0))
        #endif
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

/// Pulsante di una `ActionButtonRow`: icona sopra, nel colore del tipo di azione, e testo sotto su una
/// sola riga, come i pulsanti della scheda di un contatto. Con icona e testo affiancati tre pulsanti non
/// stavano in una riga di iPhone e il testo andava a capo a metà parola.
public struct ActionButton: View {
    private let title: LocalizedStringKey
    private let systemImage: String
    private let iconColor: Color
    private let action: () -> Void
    /// Altezza fissa dell'icona: i simboli hanno altezze diverse, e senza i testi non sarebbero allineati.
    @ScaledMetric(relativeTo: .title3) private var iconHeight: CGFloat = 26

    public init(_ title: LocalizedStringKey, systemImage: String, iconColor: Color, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.iconColor = iconColor
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .foregroundStyle(iconColor)
                    .frame(height: iconHeight)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(Color.primary)
                    // Mai a capo: se il testo non sta, `ActionButtonRow` passa alla colonna.
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 4)
        }
    }
}
