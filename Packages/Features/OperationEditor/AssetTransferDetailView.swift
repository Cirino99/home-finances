import Core
import DesignSystem
import SwiftUI

/// Dettaglio di un trasferimento di asset tra conti (PIANO-ASSET § 5.3). Si aggiorna da solo dopo una modifica.
public struct AssetTransferDetailView: View {
    private let id: AssetTransferID
    private let assets: any AssetRepository
    private let onDeleted: (() -> Void)?
    @Environment(AppRouter.self) private var router

    /// `onDeleted` sostituisce il ritorno indietro nella colonna di dettaglio di una split view o nell'inspector.
    public init(id: AssetTransferID, assets: any AssetRepository, onDeleted: (() -> Void)? = nil) {
        self.id = id
        self.assets = assets
        self.onDeleted = onDeleted
    }

    public var body: some View {
        MovementDetail(
            observe: { assets.observeTransfer(id) },
            title: { _ in String(localized: "Trasferimento di asset") },
            unavailableTitle: "Trasferimento non disponibile",
            header: { item in
                // Quote e non denaro: senza segno (PIANO-ASSET § 5.3).
                MovementDetailHeader(
                    value: String(localized: "\(AssetUnitsFormat.quantity(item.transfer.quantity)) quote"),
                    valueColor: .investment,
                    title: Text("Trasferimento \(item.fromAsset.shortName)")
                )
            },
            icon: { _ in AssetTransferIcon() },
            rows: { item in
                Section {
                    LabeledContent("Da", value: "\(item.fromAccountName) · \(Self.label(item.fromAsset))")
                    LabeledContent("A", value: "\(item.toAccountName) · \(Self.label(item.toAsset))")
                    LabeledContent("Data", value: DayFormat.long(item.transfer.date))
                    if let note = item.transfer.note {
                        LabeledContent("Nota", value: note)
                    }
                } footer: {
                    Text("Le quote mantengono il loro prezzo medio di carico; la liquidità dei conti non cambia.")
                }
            },
            timestamps: { ($0.transfer.createdAt, $0.transfer.updatedAt) },
            isFeminine: false,
            edit: { router.editor = .editAssetTransfer(id) },
            deletePrompt: "Eliminare questo trasferimento?",
            deleteMessage: "Le quote tornano sul conto di origine.",
            delete: { try await assets.deleteTransfer(id) },
            deleteFailureMessage: { error in
                guard case AssetTradeError.insufficientQuantity = error else { return nil }
                return String(localized: "Le quote ricevute sono già state vendute o spostate. Elimina prima quei movimenti.")
            },
            onDeleted: onDeleted
        )
    }

    private static func label(_ asset: Asset) -> String {
        "\(asset.symbol) · \(asset.name)"
    }
}
