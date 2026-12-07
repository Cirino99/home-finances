import SwiftUI

/// Layout comune delle righe dei movimenti (PIANO-GRAFICA § 2.3): icona, titolo e sottotitolo a sinistra,
/// valore e dettaglio a destra. Con le dimensioni di accessibilità il testo non sta su una riga: si impila (§ 9).
/// La riga è un solo elemento per VoiceOver, letto con `accessibilityLabel`.
public struct MovementRowLayout<Icon: View>: View {
    private let icon: Icon
    private let title: String
    private let subtitle: String?
    private let value: String
    private let valueColor: Color
    private let detail: String?
    private let accessibilityText: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - Parameters:
    ///   - value: importo o quantità, a destra, nel colore del tipo di movimento.
    ///   - detail: sotto il valore, di solito la data relativa.
    public init(
        title: String,
        subtitle: String? = nil,
        value: String,
        valueColor: Color,
        detail: String? = nil,
        accessibilityLabel: String,
        @ViewBuilder icon: () -> Icon
    ) {
        self.icon = icon()
        self.title = title
        self.subtitle = subtitle
        self.value = value
        self.valueColor = valueColor
        self.detail = detail
        accessibilityText = accessibilityLabel
    }

    public var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .lineLimit(isLarge ? nil : 1)
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(isLarge ? 3 : 1)
                }
            }
            if !isLarge {
                Spacer()
            }
            VStack(alignment: isLarge ? .leading : .trailing, spacing: 2) {
                Text(verbatim: value)
                    .monospacedDigit()
                    .foregroundStyle(valueColor)
                if let detail {
                    Text(verbatim: detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText))
    }
}
