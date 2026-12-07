import Core
import DesignSystem
import SwiftUI

/// Dettaglio di un'operazione (§ 8.4). Si aggiorna da solo dopo una modifica.
public struct OperationDetailView: View {
    private let id: OperationID
    private let operations: any OperationRepository
    private let onDeleted: (() -> Void)?
    @State private var item: OperationListItem?
    @State private var hasLoaded = false
    @State private var isConfirmingDelete = false
    @State private var deleteFailed = false
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    /// `onDeleted` sostituisce il ritorno indietro, dove non basta: la colonna di dettaglio
    /// di una split view non ha una schermata precedente.
    public init(id: OperationID, operations: any OperationRepository, onDeleted: (() -> Void)? = nil) {
        self.id = id
        self.operations = operations
        self.onDeleted = onDeleted
    }

    public var body: some View {
        Group {
            if let item {
                details(item)
                    .appListStyle()
            } else if hasLoaded {
                ContentUnavailableView("Operazione non disponibile", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        // Il tipo di movimento al posto di "Dettaglio" (PIANO-GRAFICA § 2.1); mai vuoto, nemmeno durante il caricamento.
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if item != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button("Modifica") { router.editor = .edit(id) }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Elimina", systemImage: "trash", role: .destructive) {
                        isConfirmingDelete = true
                    }
                    .confirmationDialog(
                        "Eliminare questa operazione?",
                        isPresented: $isConfirmingDelete,
                        titleVisibility: .visible
                    ) {
                        Button("Elimina", role: .destructive, action: delete)
                    }
                }
            }
        }
        .alert("Eliminazione non riuscita", isPresented: $deleteFailed) {
            Button("OK", role: .cancel) {}
        }
        .task {
            do {
                for try await value in operations.observeItem(id) {
                    item = value
                    hasLoaded = true
                }
            } catch {
                hasLoaded = true
            }
        }
    }

    private var title: String {
        switch item?.operation.kind {
        case .income: String(localized: "Entrata")
        case .expense: String(localized: "Uscita")
        case nil: String(localized: "Operazione")
        }
    }

    private func details(_ item: OperationListItem) -> some View {
        let operation = item.operation
        return List {
            Section {
                DetailHeader(
                    value: MoneyFormat.string(amount: operation.amount, kind: operation.kind, currency: operation.currency),
                    valueColor: operation.kind.color,
                    title: Text(verbatim: item.category.name)
                ) {
                    CategoryIcon(symbol: item.category.symbol, color: item.category.color)
                }
            }

            Section {
                LabeledContent("Data", value: DayFormat.long(operation.date))
                LabeledContent("Conto", value: item.accountName)
                if let note = operation.note {
                    LabeledContent("Nota", value: note)
                }
            }

            Section {
                LabeledContent("Creata", value: operation.createdAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Modificata", value: operation.updatedAt.formatted(date: .abbreviated, time: .shortened))
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func delete() {
        Task {
            do {
                try await operations.delete(id)
                if let onDeleted {
                    onDeleted()
                } else {
                    dismiss()
                }
            } catch {
                deleteFailed = true
            }
        }
    }
}
