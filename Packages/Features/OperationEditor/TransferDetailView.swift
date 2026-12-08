import Core
import DesignSystem
import SwiftUI

/// Dettaglio di un trasferimento (§ 8.8). Si aggiorna da solo dopo una modifica.
public struct TransferDetailView: View {
    private let id: TransferID
    private let transfers: any TransferRepository
    private let onDeleted: (() -> Void)?
    @Environment(AppRouter.self) private var router

    /// `onDeleted` sostituisce il ritorno indietro, dove non basta: la colonna di dettaglio
    /// di una split view o l'inspector del Mac non hanno una schermata precedente.
    public init(id: TransferID, transfers: any TransferRepository, onDeleted: (() -> Void)? = nil) {
        self.id = id
        self.transfers = transfers
        self.onDeleted = onDeleted
    }

    public var body: some View {
        MovementDetail(
            observe: { transfers.observeItem(id) },
            title: { _ in String(localized: "Trasferimento") },
            unavailableTitle: "Trasferimento non disponibile",
            header: { item in
                // Senza segno: per il totale un trasferimento non cambia nulla (§ 8.3).
                MovementDetailHeader(
                    value: MoneyFormat.string(minorUnits: item.transfer.amount, currency: item.transfer.currency),
                    valueColor: .transfer,
                    title: Text("Trasferimento")
                )
            },
            icon: { _ in TransferIcon() },
            rows: { item in
                Section {
                    LabeledContent("Da", value: item.fromAccountName)
                    LabeledContent("A", value: item.toAccountName)
                    LabeledContent("Data", value: DayFormat.long(item.transfer.date))
                    if let note = item.transfer.note {
                        LabeledContent("Nota", value: note)
                    }
                }
            },
            timestamps: { ($0.transfer.createdAt, $0.transfer.updatedAt) },
            isFeminine: false,
            edit: { router.editor = .editTransfer(id) },
            deletePrompt: "Eliminare questo trasferimento?",
            delete: { try await transfers.delete(id) },
            onDeleted: onDeleted
        )
    }
}
