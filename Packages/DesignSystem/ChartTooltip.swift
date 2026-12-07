import SwiftUI

public extension View {
    /// Riquadro dei valori selezionati in un grafico. Lo sfondo è pieno e non sfocato perché il riquadro
    /// sta sopra le barre: con un materiale i loro colori passerebbero attraverso il testo.
    func chartTooltip() -> some View {
        padding(8)
            .background(Color.chartTooltipBackground, in: RoundedRectangle(cornerRadius: DesignMetrics.cornerRadius))
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
    }
}

private extension Color {
    /// Un gradino sopra le schede della lista, così il riquadro si stacca dalla scheda del grafico.
    static var chartTooltipBackground: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(uiColor: .tertiarySystemGroupedBackground)
        #endif
    }
}
