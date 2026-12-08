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

/// Un filtro a pillola con un menu (MIGLIORIE-GRAFICHE G4). Spento mostra il nome del filtro con la freccia
/// ("Categoria ▾"); acceso è pieno, con il valore scelto e la ✕ che lo toglie ("Spesa ✕"). Non solo il colore:
/// cambiano anche il testo, il grassetto e la ✕.
public struct MenuPill<MenuContent: View>: View {
    private let title: String
    private let value: String?
    private let onClear: () -> Void
    private let menu: MenuContent

    /// - Parameters:
    ///   - title: il nome del filtro, per esempio "Categoria".
    ///   - value: il valore scelto, o `nil` se il filtro è spento.
    public init(_ title: String, value: String?, onClear: @escaping () -> Void, @ViewBuilder menu: () -> MenuContent) {
        self.title = title
        self.value = value
        self.onClear = onClear
        self.menu = menu()
    }

    public var body: some View {
        let isActive = value != nil
        HStack(spacing: 2) {
            Menu {
                menu
            } label: {
                HStack(spacing: 4) {
                    Text(value ?? title)
                        .lineLimit(1)
                    if !isActive {
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, isActive ? 4 : 14)
                // Area toccabile di almeno 44 punti (MIGLIORIE-GRAFICHE § 5).
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(value ?? String(localized: "Tutti"))
            if isActive {
                Button(action: onClear) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .padding(.leading, 4)
                        .padding(.trailing, 12)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Togli il filtro \(title)"))
            }
        }
        .font(.subheadline.weight(isActive ? .semibold : .regular))
        .foregroundStyle(isActive ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .background(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Capsule())
        .fixedSize()
    }
}
