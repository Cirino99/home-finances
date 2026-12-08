import Core
import DesignSystem
import SwiftUI

/// Dettaglio di un'operazione (§ 8.4). Si aggiorna da solo dopo una modifica.
public struct OperationDetailView: View {
    private let id: OperationID
    private let operations: any OperationRepository
    private let onDeleted: (() -> Void)?
    @Environment(AppRouter.self) private var router

    /// `onDeleted` sostituisce il ritorno indietro, dove non basta: la colonna di dettaglio
    /// di una split view o l'inspector del Mac non hanno una schermata precedente.
    public init(id: OperationID, operations: any OperationRepository, onDeleted: (() -> Void)? = nil) {
        self.id = id
        self.operations = operations
        self.onDeleted = onDeleted
    }

    public var body: some View {
        MovementDetail(
            observe: { operations.observeItem(id) },
            title: { item in
                switch item?.operation.kind {
                case .income: String(localized: "Entrata")
                case .expense: String(localized: "Uscita")
                case nil: String(localized: "Operazione")
                }
            },
            unavailableTitle: "Operazione non disponibile",
            header: { item in
                let operation = item.operation
                return MovementDetailHeader(
                    value: MoneyFormat.string(amount: operation.amount, kind: operation.kind, currency: operation.currency),
                    valueColor: operation.kind.color,
                    title: Text(verbatim: item.category.name)
                )
            },
            icon: { item in
                CategoryIcon(symbol: item.category.symbol, color: item.category.color)
            },
            rows: { item in
                Section {
                    LabeledContent("Data", value: DayFormat.long(item.operation.date))
                    LabeledContent("Conto", value: item.accountName)
                    if let note = item.operation.note {
                        LabeledContent("Nota", value: note)
                    }
                }
            },
            timestamps: { ($0.operation.createdAt, $0.operation.updatedAt) },
            isFeminine: true,
            edit: { router.editor = .edit(id) },
            deletePrompt: "Eliminare questa operazione?",
            delete: { try await operations.delete(id) },
            onDeleted: onDeleted
        )
    }
}
