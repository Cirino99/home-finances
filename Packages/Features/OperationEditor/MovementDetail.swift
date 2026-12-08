import Core
import DesignSystem
import SwiftUI

/// Come si presenta il dettaglio di un movimento.
public enum MovementDetailStyle: Sendable {
    /// Una pagina: titolo e toolbar con Modifica ed Elimina, testata grande (iPhone, iPad, stack del Mac).
    case page
    /// L'inspector del Mac (MIGLIORIE-GRAFICHE M1, M2): niente titolo né toolbar propri, testata compatta,
    /// Modifica… ed Elimina come pulsanti in fondo.
    case inspector
}

public extension EnvironmentValues {
    @Entry var movementDetailStyle = MovementDetailStyle.page
}

/// La testata di un dettaglio: importo o quantità, il suo colore e cosa è.
struct MovementDetailHeader {
    let value: String
    let valueColor: Color
    let title: Text
}

/// Il contenitore comune dei quattro dettagli: operazione, trasferimento, acquisto o vendita, trasferimento di
/// asset (PULIZIA-CODICE § 2.1). Legge il movimento e lo tiene aggiornato, mostra caricamento e "non disponibile",
/// la testata, le righe passate da fuori, le date di creazione e modifica, e gestisce Modifica, la conferma
/// d'eliminazione e il suo errore. Ogni dettaglio dice solo cosa mostrare e come eliminarlo.
struct MovementDetail<Item: Sendable, Icon: View, Rows: View>: View {
    /// Il movimento e i suoi aggiornamenti; `nil` se non c'è più.
    let observe: () -> AsyncThrowingStream<Item?, any Error>
    /// Il tipo di movimento al posto di "Dettaglio" (PIANO-GRAFICA § 2.1); mai vuoto, nemmeno durante il caricamento.
    let title: (Item?) -> String
    let unavailableTitle: LocalizedStringKey
    let header: (Item) -> MovementDetailHeader
    let icon: (Item) -> Icon
    /// Le sezioni specifiche: conto, data, nota, quote…
    let rows: (Item) -> Rows
    let timestamps: (Item) -> (created: Date, updated: Date)
    /// "Creata" e "Modificata" per un'operazione, "Creato" e "Modificato" per gli altri.
    let isFeminine: Bool
    let edit: () -> Void
    let deletePrompt: LocalizedStringKey
    let deleteMessage: LocalizedStringKey?
    let delete: () async throws -> Void
    /// Il messaggio per un errore noto; `nil` per "Riprova.".
    let deleteFailureMessage: (any Error) -> String?
    /// Sostituisce il ritorno indietro dove non basta: la colonna di una split view o l'inspector.
    let onDeleted: (() -> Void)?

    @State private var item: Item?
    @State private var hasLoaded = false
    @State private var isConfirmingDelete = false
    @State private var deleteError: String?
    @Environment(\.movementDetailStyle) private var style
    @Environment(\.dismiss) private var dismiss

    // Esplicito: le proprietà `@State` private renderebbero privato quello generato.
    init(
        observe: @escaping () -> AsyncThrowingStream<Item?, any Error>,
        title: @escaping (Item?) -> String,
        unavailableTitle: LocalizedStringKey,
        header: @escaping (Item) -> MovementDetailHeader,
        @ViewBuilder icon: @escaping (Item) -> Icon,
        @ViewBuilder rows: @escaping (Item) -> Rows,
        timestamps: @escaping (Item) -> (created: Date, updated: Date),
        isFeminine: Bool,
        edit: @escaping () -> Void,
        deletePrompt: LocalizedStringKey,
        deleteMessage: LocalizedStringKey? = nil,
        delete: @escaping () async throws -> Void,
        deleteFailureMessage: @escaping (any Error) -> String? = { _ in nil },
        onDeleted: (() -> Void)?
    ) {
        self.observe = observe
        self.title = title
        self.unavailableTitle = unavailableTitle
        self.header = header
        self.icon = icon
        self.rows = rows
        self.timestamps = timestamps
        self.isFeminine = isFeminine
        self.edit = edit
        self.deletePrompt = deletePrompt
        self.deleteMessage = deleteMessage
        self.delete = delete
        self.deleteFailureMessage = deleteFailureMessage
        self.onDeleted = onDeleted
    }

    var body: some View {
        Group {
            if let item {
                content(item)
                    .appListStyle()
            } else if hasLoaded {
                ContentUnavailableView(unavailableTitle, systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .modifier(PageChrome(
            isEnabled: style == .page,
            title: title(item),
            hasItem: item != nil,
            edit: edit,
            requestDelete: { isConfirmingDelete = true },
            confirmation: confirmation
        ))
        .alert(
            "Eliminazione non riuscita",
            isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } }),
            presenting: deleteError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
        .task {
            do {
                for try await value in observe() {
                    item = value
                    hasLoaded = true
                }
            } catch {
                hasLoaded = true
            }
        }
    }

    private func content(_ item: Item) -> some View {
        let header = header(item)
        let dates = timestamps(item)
        return List {
            Section {
                switch style {
                case .page:
                    DetailHeader(value: header.value, valueColor: header.valueColor, title: header.title) {
                        icon(item)
                    }
                case .inspector:
                    // Compatta: l'inspector è largo circa 300 punti.
                    HStack(spacing: 12) {
                        icon(item)
                        VStack(alignment: .leading, spacing: 2) {
                            header.title
                                .font(.headline)
                            Text(verbatim: header.value)
                                .font(.title2.bold())
                                .monospacedDigit()
                                .foregroundStyle(header.valueColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
            }

            rows(item)

            Section {
                LabeledContent(isFeminine ? "Creata" : "Creato", value: dates.created.formatted(date: .abbreviated, time: .shortened))
                LabeledContent(isFeminine ? "Modificata" : "Modificato", value: dates.updated.formatted(date: .abbreviated, time: .shortened))
            }
            .font(.footnote)
            .foregroundStyle(.secondary)

            if style == .inspector {
                Section {
                    HStack {
                        Button("Modifica…", action: edit)
                            .frame(maxWidth: .infinity)
                        Button("Elimina", role: .destructive) { isConfirmingDelete = true }
                            .frame(maxWidth: .infinity)
                            .modifier(confirmation)
                    }
                    .controlSize(.large)
                }
            }
        }
    }

    /// La conferma d'eliminazione, attaccata al pulsante che la apre: su iOS 26 è un popover che punta lì.
    private var confirmation: DeleteConfirmation {
        DeleteConfirmation(
            isPresented: $isConfirmingDelete,
            prompt: deletePrompt,
            message: deleteMessage,
            onConfirm: performDelete
        )
    }

    private func performDelete() {
        Task {
            do {
                try await delete()
                if let onDeleted {
                    onDeleted()
                } else {
                    dismiss()
                }
            } catch {
                deleteError = deleteFailureMessage(error) ?? String(localized: "Riprova.")
            }
        }
    }
}

/// "Eliminare questo movimento?" con il pulsante Elimina e, se serve, una spiegazione.
private struct DeleteConfirmation: ViewModifier {
    @Binding var isPresented: Bool
    let prompt: LocalizedStringKey
    let message: LocalizedStringKey?
    let onConfirm: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(prompt, isPresented: $isPresented, titleVisibility: .visible) {
            Button("Elimina", role: .destructive, action: onConfirm)
        } message: {
            if let message {
                Text(message)
            }
        }
    }
}

/// Titolo e toolbar della pagina. Nell'inspector non ci sono: le azioni sono in fondo al dettaglio.
private struct PageChrome: ViewModifier {
    let isEnabled: Bool
    let title: String
    let hasItem: Bool
    let edit: () -> Void
    let requestDelete: () -> Void
    let confirmation: DeleteConfirmation

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .navigationTitle(title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    if hasItem {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Modifica", action: edit)
                        }
                        ToolbarItem(placement: .destructiveAction) {
                            Button("Elimina", systemImage: "trash", role: .destructive, action: requestDelete)
                                .modifier(confirmation)
                        }
                    }
                }
        } else {
            content
        }
    }
}
