import SwiftUI

/// Filtri come pulsanti a pillola, uno solo attivo (MIGLIORIE-GRAFICHE C1): si vede subito che cosa si sta
/// filtrando. Quello attivo ha il fondo tinto, il bordo nel colore dell'accento e il testo in grassetto, non solo
/// il colore; il testo resta nel colore principale, per un contrasto di almeno 4,5:1. Gli altri hanno il fondo
/// neutro. In una riga che scorre in orizzontale se non ci stanno, per esempio con il testo grande.
public struct FilterPills<Value: Hashable>: View {
    private let options: [(value: Value, title: LocalizedStringKey)]
    @Binding private var selection: Value

    public init(_ options: [(value: Value, title: LocalizedStringKey)], selection: Binding<Value>) {
        self.options = options
        _selection = selection
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.value) { option in
                    let isSelected = option.value == selection
                    Button {
                        selection = option.value
                    } label: {
                        Text(option.title)
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 14)
                            // Area toccabile di almeno 44 punti (MIGLIORIE-GRAFICHE § 5).
                            .frame(minHeight: 44)
                            .background(isSelected ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.quaternary), in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2)
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .scrollClipDisabled()
    }
}
