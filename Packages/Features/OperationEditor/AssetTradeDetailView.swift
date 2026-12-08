import Core
import DesignSystem
import SwiftUI

/// Dettaglio di un acquisto, di una vendita o di un asset già posseduto (§ 8.9). Si aggiorna da solo
/// dopo una modifica.
public struct AssetTradeDetailView: View {
    private let id: AssetTradeID
    private let assets: any AssetRepository
    private let onDeleted: (() -> Void)?
    @Environment(AppRouter.self) private var router

    /// `onDeleted` sostituisce il ritorno indietro, dove non basta: la colonna di dettaglio
    /// di una split view o l'inspector del Mac non hanno una schermata precedente.
    public init(id: AssetTradeID, assets: any AssetRepository, onDeleted: (() -> Void)? = nil) {
        self.id = id
        self.assets = assets
        self.onDeleted = onDeleted
    }

    public var body: some View {
        MovementDetail(
            observe: { assets.observeTrade(id) },
            title: { item in item.map { String(localized: $0.trade.kind.title) } ?? String(localized: "Movimento") },
            unavailableTitle: "Movimento non disponibile",
            header: { item in
                let trade = item.trade
                // Acquisto "−" e vendita "+", come uscite ed entrate; un asset già posseduto non ha segno,
                // perché non cambia la liquidità (§ 8.9).
                return MovementDetailHeader(
                    value: MoneyFormat.string(
                        minorUnits: trade.kind == .opening ? trade.amount : item.signedAmount,
                        currency: item.asset.currency,
                        signed: trade.kind != .opening
                    ),
                    valueColor: .investment,
                    title: Text(trade.kind.title)
                )
            },
            icon: { item in AssetTradeIcon(kind: item.trade.kind) },
            rows: { item in
                let trade = item.trade
                let currency = item.asset.currency
                Section {
                    LabeledContent("Asset", value: "\(item.asset.symbol) · \(item.asset.name)")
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
            },
            timestamps: { ($0.trade.createdAt, $0.trade.updatedAt) },
            isFeminine: false,
            edit: { router.editor = .editTrade(id) },
            deletePrompt: "Eliminare questo movimento?",
            delete: { try await assets.deleteTrade(id) },
            deleteFailureMessage: { error in
                guard case AssetTradeError.insufficientQuantity = error else { return nil }
                return String(localized: "Senza questo movimento, una vendita successiva supererebbe la quantità posseduta. Elimina prima la vendita.")
            },
            onDeleted: onDeleted
        )
    }
}
