import Core
import DesignSystem
import SwiftUI

/// Dettaglio di un acquisto, di una vendita o di un asset già posseduto (§ 8.9). Si aggiorna da solo
/// dopo una modifica.
public struct AssetTradeDetailView: View {
    private let id: AssetTradeID
    private let assets: any AssetRepository
    private let onDeleted: (() -> Void)?
    @State private var item: AssetTradeListItem?
    @State private var hasLoaded = false
    @State private var isConfirmingDelete = false
    @State private var deleteError: String?
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    /// `onDeleted` sostituisce il ritorno indietro, dove non basta: la colonna di dettaglio
    /// di una split view non ha una schermata precedente.
    public init(id: AssetTradeID, assets: any AssetRepository, onDeleted: (() -> Void)? = nil) {
        self.id = id
        self.assets = assets
        self.onDeleted = onDeleted
    }

    public var body: some View {
        Group {
            if let item {
                details(item)
            } else if hasLoaded {
                ContentUnavailableView("Movimento non disponibile", systemImage: "exclamationmark.triangle")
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
                    Button("Modifica") { router.editor = .editTrade(id) }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Elimina", systemImage: "trash", role: .destructive) {
                        isConfirmingDelete = true
                    }
                    .confirmationDialog(
                        "Eliminare questo movimento?",
                        isPresented: $isConfirmingDelete,
                        titleVisibility: .visible
                    ) {
                        Button("Elimina", role: .destructive, action: delete)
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
                for try await value in assets.observeTrade(id) {
                    item = value
                    hasLoaded = true
                }
            } catch {
                hasLoaded = true
            }
        }
    }

    private func details(_ item: AssetTradeListItem) -> some View {
        let trade = item.trade
        let currency = item.asset.currency
        return List {
            Section {
                VStack(spacing: 12) {
                    // Acquisto "−" e vendita "+", come uscite ed entrate; un asset già posseduto non ha segno,
                    // perché non cambia la liquidità (§ 8.9).
                    Text(MoneyFormat.string(minorUnits: trade.kind == .opening ? trade.amount : item.signedAmount, currency: currency, signed: trade.kind != .opening))
                        .font(.largeTitle.bold())
                        .monospacedDigit()
                        .foregroundStyle(Color.investment)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)

                    HStack(spacing: 8) {
                        AssetIcon(kind: item.asset.kind)
                        Text(trade.kind.title)
                            .font(.headline)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowSeparator(.hidden)
                .accessibilityElement(children: .combine)
            }

            Section {
                LabeledContent("Asset", value: item.asset.symbol.map { "\($0) · \(item.asset.name)" } ?? item.asset.name)
                LabeledContent("Conto", value: item.accountName)
                LabeledContent("Quantità", value: AssetUnitsFormat.quantity(trade.quantity))
                LabeledContent(
                    trade.kind == .opening ? "Prezzo medio di carico" : "Prezzo unitario",
                    value: AssetUnitsFormat.price(
                        TradeMath.unitPriceUnits(amount: trade.amount, quantity: trade.quantity), currency: currency
                    )
                )
                LabeledContent("Data", value: DayFormat.long(trade.date))
                if let note = trade.note {
                    LabeledContent("Nota", value: note)
                }
            } footer: {
                if trade.kind == .opening {
                    Text("Asset che possedevi già: non ha cambiato la liquidità del conto.")
                }
            }

            Section {
                LabeledContent("Creato", value: trade.createdAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Modificato", value: trade.updatedAt.formatted(date: .abbreviated, time: .shortened))
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func delete() {
        Task {
            do {
                try await assets.deleteTrade(id)
                if let onDeleted {
                    onDeleted()
                } else {
                    dismiss()
                }
            } catch AssetTradeError.insufficientQuantity {
                deleteError = String(localized: "Senza questo movimento, una vendita successiva supererebbe la quantità posseduta. Elimina prima la vendita.")
            } catch {
                deleteError = String(localized: "Riprova.")
            }
        }
    }
}
