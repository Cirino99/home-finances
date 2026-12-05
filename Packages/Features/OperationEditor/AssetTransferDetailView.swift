import Core
import DesignSystem
import SwiftUI

/// Dettaglio di un trasferimento di asset tra conti (PIANO-ASSET § 5.3). Si aggiorna da solo dopo una modifica.
public struct AssetTransferDetailView: View {
    private let id: AssetTransferID
    private let assets: any AssetRepository
    private let onDeleted: (() -> Void)?
    @State private var item: AssetTransferListItem?
    @State private var hasLoaded = false
    @State private var isConfirmingDelete = false
    @State private var deleteError: String?
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    /// `onDeleted` sostituisce il ritorno indietro nella colonna di dettaglio di una split view.
    public init(id: AssetTransferID, assets: any AssetRepository, onDeleted: (() -> Void)? = nil) {
        self.id = id
        self.assets = assets
        self.onDeleted = onDeleted
    }

    public var body: some View {
        Group {
            if let item {
                details(item)
            } else if hasLoaded {
                ContentUnavailableView("Trasferimento non disponibile", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Dettaglio")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if item != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button("Modifica") { router.editor = .editAssetTransfer(id) }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Elimina", systemImage: "trash", role: .destructive) {
                        isConfirmingDelete = true
                    }
                    .confirmationDialog(
                        "Eliminare questo trasferimento?",
                        isPresented: $isConfirmingDelete,
                        titleVisibility: .visible
                    ) {
                        Button("Elimina", role: .destructive, action: delete)
                    } message: {
                        Text("Le quote tornano sul conto di origine.")
                    }
                }
            }
        }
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
                for try await value in assets.observeTransfer(id) {
                    item = value
                    hasLoaded = true
                }
            } catch {
                hasLoaded = true
            }
        }
    }

    private func details(_ item: AssetTransferListItem) -> some View {
        let transfer = item.transfer
        return List {
            Section {
                VStack(spacing: 12) {
                    // Quote e non denaro: senza segno (PIANO-ASSET § 5.3).
                    Text("\(AssetUnitsFormat.quantity(transfer.quantity)) quote")
                        .font(.largeTitle.bold())
                        .monospacedDigit()
                        .foregroundStyle(Color.investment)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)

                    HStack(spacing: 8) {
                        AssetIcon(kind: item.fromAsset.kind)
                        Text("Trasferimento \(item.fromAsset.shortName)")
                            .font(.headline)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowSeparator(.hidden)
                .accessibilityElement(children: .combine)
            }

            Section {
                LabeledContent("Da", value: "\(item.fromAccountName) · \(label(item.fromAsset))")
                LabeledContent("A", value: "\(item.toAccountName) · \(label(item.toAsset))")
                LabeledContent("Data", value: DayFormat.long(transfer.date))
                if let note = transfer.note {
                    LabeledContent("Nota", value: note)
                }
            } footer: {
                Text("Le quote mantengono il loro prezzo medio di carico; la liquidità dei conti non cambia.")
            }

            Section {
                LabeledContent("Creato", value: transfer.createdAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Modificato", value: transfer.updatedAt.formatted(date: .abbreviated, time: .shortened))
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func label(_ asset: Asset) -> String {
        asset.symbol.map { "\($0) · \(asset.name)" } ?? asset.name
    }

    private func delete() {
        Task {
            do {
                try await assets.deleteTransfer(id)
                if let onDeleted {
                    onDeleted()
                } else {
                    dismiss()
                }
            } catch AssetTradeError.insufficientQuantity {
                deleteError = String(localized: "Le quote ricevute sono già state vendute o spostate. Elimina prima quei movimenti.")
            } catch {
                deleteError = String(localized: "Riprova.")
            }
        }
    }
}
