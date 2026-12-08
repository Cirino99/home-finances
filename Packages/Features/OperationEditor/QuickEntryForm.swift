#if os(iOS)
import Core
import DesignSystem
import GameController
import SwiftUI

/// Inserimento rapido di una nuova operazione su iPhone e iPad (MIGLIORIE-GRAFICHE G3): importo grande con il
/// tastierino, le categorie più usate a pulsante, conto, data e nota già compilati. Una spesa comune si
/// registra con importo, categoria e Salva. Tipo, Annulla e Salva stanno nella barra di `OperationEditorView`.
struct QuickEntryForm: View {
    @Bindable var model: OperationEditorModel
    /// Con una tastiera fisica il tastierino non serve: l'importo si scrive con i tasti.
    @State private var hasHardwareKeyboard = GCKeyboard.coalesced != nil
    @FocusState private var isAmountFocused: Bool
    @FocusState private var isNoteFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                amount
                categories
                details
                if model.saveFailed {
                    Text("Salvataggio non riuscito. Riprova.")
                        .foregroundStyle(.red)
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemGroupedBackground))
        .safeAreaInset(edge: .bottom) {
            // Con la tastiera di sistema aperta per la nota il tastierino starebbe sopra di lei.
            if !hasHardwareKeyboard && !isNoteFocused {
                AmountKeypad { model.press($0) }
            }
        }
        .navigationDestination(for: AllCategoriesRoute.self) { _ in
            AllCategoriesView(categories: model.visibleCategories, selection: $model.categoryID)
        }
        .onAppear { isAmountFocused = true }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .GCKeyboardDidConnect) {
                hasHardwareKeyboard = true
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .GCKeyboardDidDisconnect) {
                hasHardwareKeyboard = GCKeyboard.coalesced != nil
            }
        }
    }

    // MARK: Importo

    private var amount: some View {
        VStack(spacing: 4) {
            Text(amountText)
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(model.amountText.isEmpty ? .secondary : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            Text("Importo")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Importo")
        .accessibilityValue(amountText)
        // Con una tastiera fisica le cifre arrivano qui.
        .focusable()
        .focused($isAmountFocused)
        .onKeyPress(phases: .down) { press in
            if press.key == .delete {
                model.press(.delete)
                return .handled
            }
            let characters = press.characters
            if characters.count == 1, let digit = Int(characters) {
                model.press(.digit(digit))
                return .handled
            }
            if characters == "," || characters == "." {
                model.press(.decimalSeparator)
                return .handled
            }
            return .ignored
        }
    }

    /// "62,30 €": il testo come lo si scrive, con il simbolo della valuta del conto.
    private var amountText: String {
        let typed = model.amountText.isEmpty ? "0" : model.amountText
        guard let currency = model.currency else { return typed }
        return "\(typed) \(Self.symbol(for: currency))"
    }

    private static func symbol(for currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.currencySymbol ?? currency
    }

    // MARK: Categorie

    private var categories: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Categoria · le più usate")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            FlowLayout(spacing: 8) {
                ForEach(model.quickCategories) { category in
                    CategoryPill(category: category, isSelected: model.categoryID == category.id) {
                        model.categoryID = category.id
                    }
                }
                NavigationLink(value: AllCategoriesRoute()) {
                    Text("Tutte…")
                        .pillStyle(isSelected: false, tint: .accentColor)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Conto, data e nota

    private var details: some View {
        VStack(spacing: 0) {
            if model.showsAccountPicker {
                LabeledContent("Conto") {
                    Picker("Conto", selection: $model.accountID) {
                        ForEach(model.visibleAccounts) { account in
                            AccountLabel(account).tag(Optional(account.id))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
                .detailRow()
                Divider().padding(.leading)
            }
            DateField("Data", selection: $model.date)
                .detailRow()
            Divider().padding(.leading)
            TextField("Nota", text: $model.note, prompt: Text("Nota (facoltativa)"), axis: .vertical)
                .lineLimit(1...4)
                .focused($isNoteFocused)
                .detailRow()
            if model.note.count > OperationDraft.maxNoteLength {
                Text("Massimo \(OperationDraft.maxNoteLength) caratteri.")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding([.horizontal, .bottom])
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: DesignMetrics.cornerRadius))
    }
}

/// "Tutte…": l'elenco completo delle categorie del tipo, nello stesso foglio.
private struct AllCategoriesRoute: Hashable {}

private struct AllCategoriesView: View {
    let categories: [OperationCategory]
    @Binding var selection: CategoryID?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(categories) { category in
            Button {
                selection = category.id
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    CategoryIcon(symbol: category.symbol, color: category.color)
                    Text(category.name)
                        .foregroundStyle(Color.primary)
                    Spacer()
                    if selection == category.id {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityAddTraits(selection == category.id ? .isSelected : [])
        }
        .navigationTitle("Categoria")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Pulsante a pillola di una categoria: piena nel colore della categoria quando è scelta.
private struct CategoryPill: View {
    let category: OperationCategory
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(category.name, systemImage: category.symbol)
                .pillStyle(isSelected: isSelected, tint: category.color.color)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension View {
    /// Pillola alta almeno 44 punti: scelta con un bordo e il fondo tinto, non solo col colore.
    func pillStyle(isSelected: Bool, tint: Color) -> some View {
        font(.subheadline.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(
                isSelected ? tint.opacity(0.22) : Color(uiColor: .secondarySystemGroupedBackground),
                in: Capsule()
            )
            .overlay {
                Capsule().strokeBorder(isSelected ? tint : Color.clear, lineWidth: 2)
            }
            .contentShape(Capsule())
    }

    func detailRow() -> some View {
        padding(.horizontal)
            .frame(minHeight: 44)
            .padding(.vertical, 4)
    }
}

/// Tastierino numerico dell'importo, con il separatore dei decimali della lingua e la cancellazione.
private struct AmountKeypad: View {
    let onKey: (AmountKey) -> Void
    @ScaledMetric(relativeTo: .title2) private var keyHeight: CGFloat = 48

    private let separator = Locale.current.decimalSeparator ?? ","

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { digit in
                        key(Text(String(digit)), accessibilityLabel: Text(String(digit))) { onKey(.digit(digit)) }
                    }
                }
            }
            GridRow {
                key(Text(separator), accessibilityLabel: Text("Virgola")) { onKey(.decimalSeparator) }
                key(Text("0"), accessibilityLabel: Text("0")) { onKey(.digit(0)) }
                key(Image(systemName: "delete.left"), accessibilityLabel: Text("Cancella")) { onKey(.delete) }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func key(_ label: some View, accessibilityLabel: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label
                .font(.title2)
                .foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity, minHeight: keyHeight)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: DesignMetrics.cornerRadius))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}
#endif
