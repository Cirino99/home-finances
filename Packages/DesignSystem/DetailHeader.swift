import SwiftUI

/// Testata dei dettagli (PIANO-GRAFICA § 2.3): importo, valore o quantità grande, sotto icona e titolo,
/// e sotto ancora, se serve, un'informazione in più come il profitto di un asset. È la prima riga di una
/// sezione di `List`, senza separatore, e VoiceOver la legge come un solo elemento.
public struct DetailHeader<Icon: View, Accessory: View>: View {
    private let value: String
    private let valueColor: Color
    private let title: Text
    private let icon: Icon
    private let accessory: Accessory

    public init(
        value: String,
        valueColor: Color,
        title: Text,
        @ViewBuilder icon: () -> Icon,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.value = value
        self.valueColor = valueColor
        self.title = title
        self.icon = icon()
        self.accessory = accessory()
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
                    .multilineTextAlignment(.center)
            }

            accessory
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
    }
}

public extension DetailHeader where Accessory == EmptyView {
    init(value: String, valueColor: Color, title: Text, @ViewBuilder icon: () -> Icon) {
        self.init(value: value, valueColor: valueColor, title: title, icon: icon) { EmptyView() }
    }
}
