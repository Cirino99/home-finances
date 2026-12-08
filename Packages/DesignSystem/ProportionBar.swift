import SwiftUI

/// Barra orizzontale con uno o più tratti colorati, ciascuno una frazione della larghezza (MIGLIORIE-GRAFICHE G2, S3).
///
/// Disegnata con un `Layout` e non con `GeometryReader`: dentro le righe di un elenco del Mac, un `GeometryReader`
/// faceva misurare male le righe (Home schiacciata al primo caricamento) e poteva bloccare l'app (Statistiche).
/// Il `Layout` prende la larghezza proposta dalla riga e non chiede altro. È decorativa: l'informazione sta nel testo.
public struct ProportionBar: View {
    public struct Segment {
        let fraction: Double
        let color: Color

        public init(fraction: Double, color: Color) {
            self.fraction = fraction
            self.color = color
        }
    }

    private let segments: [Segment]
    private let height: CGFloat

    /// - Parameter segments: dall'inizio della barra; le frazioni oltre 1 in tutto vengono tagliate.
    public init(_ segments: [Segment], height: CGFloat) {
        self.segments = segments
        self.height = height
    }

    public var body: some View {
        BarLayout(fractions: segments.map(\.fraction), minimumWidth: height) {
            Capsule()
                .fill(.quaternary)
            ForEach(segments.indices, id: \.self) { index in
                // Un solo tratto ha le estremità arrotondate come la barra; più tratti sono ritagliati dalla capsula.
                if segments.count == 1 {
                    Capsule().fill(segments[index].color)
                } else {
                    Rectangle().fill(segments[index].color)
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// Il primo elemento è lo sfondo, largo quanto la barra; gli altri sono i tratti, uno dopo l'altro.
private struct BarLayout: Layout {
    let fractions: [Double]
    /// Un tratto diverso da zero resta visibile anche se piccolissimo.
    let minimumWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let background = subviews.first else { return }
        background.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        var x = bounds.minX
        for (subview, fraction) in zip(subviews.dropFirst(), fractions) {
            let remaining = bounds.maxX - x
            var width = bounds.width * min(max(fraction, 0), 1)
            if fraction > 0 { width = max(width, minimumWidth) }
            width = min(width, remaining)
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width
        }
    }
}
