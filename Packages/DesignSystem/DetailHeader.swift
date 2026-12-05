import SwiftUI

/// Testata dei dettagli dei movimenti (PIANO-GRAFICA § 2.3): importo o quantità grande nel colore del tipo,
/// sotto icona e titolo. È la prima riga di una sezione di `List`, senza separatore, e VoiceOver la legge
/// come un solo elemento.
public struct DetailHeader<Icon: View>: View {
    private let value: String
    private let valueColor: Color
    private let title: Text
    private let icon: Icon

    public init(value: String, valueColor: Color, title: Text, @ViewBuilder icon: () -> Icon) {
        self.value = value
        self.valueColor = valueColor
        self.title = title
        self.icon = icon()
    }

    public var body: some View {
        VStack(spacing: 12) {
            Text(verbatim: value)
                .font(.largeTitle.bold())
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .minimumScaleFactor(0.5)
                .lineLimit(1)

            HStack(spacing: 8) {
                icon
                title
                    .font(.headline)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
    }
}
