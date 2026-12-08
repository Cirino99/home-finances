import Core
import SwiftUI

/// Riga di un trasferimento negli elenchi (§ 8.8).
public struct TransferRow: View {
    private let item: TransferListItem
    private let today: Day
    private let account: AccountID?
    private let titleRelativeToAccount: Bool

    /// `account` è il conto di riferimento, per esempio quello filtrato: l'importo prende il segno
    /// rispetto a quel conto. Senza, il trasferimento non ha segno (§ 8.3). Con `titleRelativeToAccount`
    /// anche il titolo è visto da quel conto: "Verso Risparmi", "Da Conto principale" (MIGLIORIE-GRAFICHE C1).
    public init(item: TransferListItem, today: Day, account: AccountID? = nil, titleRelativeToAccount: Bool = false) {
        self.item = item
        self.today = today
        self.account = account
        self.titleRelativeToAccount = titleRelativeToAccount
    }

    public var body: some View {
        MovementRowLayout(
            title: titleRelativeToAccount ? item.title(for: account) : item.title,
            subtitle: item.transfer.note,
            value: amountText,
            valueColor: .transfer,
            detail: DayFormat.relative(item.transfer.date, today: today),
            accessibilityLabel: accessibilityText
        ) {
            TransferIcon()
        }
    }

    private var amountText: String {
        let transfer = item.transfer
        if let signed = transfer.signedAmount(for: account) {
            return MoneyFormat.string(minorUnits: signed, currency: transfer.currency, signed: true)
        }
        return MoneyFormat.string(minorUnits: transfer.amount, currency: transfer.currency)
    }

    /// "Trasferimento, 200,00 €, da Conto principale a Risparmi, Oggi" (§ 8.8). Con un conto
    /// di riferimento l'importo ha il segno, come a schermo: dice se i soldi escono o entrano.
    private var accessibilityText: String {
        let transfer = item.transfer
        let parts: [String?] = [
            String(localized: "Trasferimento"),
            amountText,
            String(localized: "da \(item.fromAccountName) a \(item.toAccountName)"),
            DayFormat.relative(transfer.date, today: today),
            transfer.note,
        ]
        return parts.compactMap(\.self).joined(separator: ", ")
    }
}

/// Riga di un acquisto o di una vendita di asset negli elenchi dei movimenti (§ 8.9).
public struct AssetTradeMovementRow: View {
    private let item: AssetTradeListItem
    private let today: Day

    public init(item: AssetTradeListItem, today: Day) {
        self.item = item
        self.today = today
    }

    public var body: some View {
        MovementRowLayout(
            title: title,
            subtitle: subtitle,
            value: amountText,
            valueColor: .investment,
            detail: DayFormat.relative(item.trade.date, today: today),
            accessibilityLabel: accessibilityText
        ) {
            AssetTradeIcon(kind: item.trade.kind)
        }
    }

    /// "Acquisto VWCE", "Vendita Bitcoin".
    private var title: String {
        "\(String(localized: item.trade.kind.title)) \(item.asset.shortName)"
    }

    /// "12 quote · Broker", con la nota se c'è.
    private var subtitle: String {
        let quantity = String(localized: "\(AssetUnitsFormat.quantity(item.trade.quantity)) quote")
        return [quantity, item.accountName, item.trade.note].compactMap(\.self).joined(separator: " · ")
    }

    /// "−" per l'acquisto, "+" per la vendita, come uscite ed entrate (§ 8.9).
    private var amountText: String {
        MoneyFormat.string(minorUnits: item.signedAmount, currency: item.asset.currency, signed: true)
    }

    /// "Acquisto, VWCE, 12 quote, −1.320,00 €, Broker, Oggi".
    private var accessibilityText: String {
        let parts: [String?] = [
            String(localized: item.trade.kind.title),
            item.asset.shortName,
            String(localized: "\(AssetUnitsFormat.quantity(item.trade.quantity)) quote"),
            amountText,
            item.accountName,
            DayFormat.relative(item.trade.date, today: today),
            item.trade.note,
        ]
        return parts.compactMap(\.self).joined(separator: ", ")
    }
}

/// Riga di un trasferimento di asset tra conti negli elenchi dei movimenti (PIANO-ASSET § 5.3):
/// al posto dell'importo la quantità, senza segno, perché non è denaro che entra o esce.
public struct AssetTransferMovementRow: View {
    private let item: AssetTransferListItem
    private let today: Day

    public init(item: AssetTransferListItem, today: Day) {
        self.item = item
        self.today = today
    }

    public var body: some View {
        MovementRowLayout(
            title: title,
            subtitle: subtitle,
            value: quantityText,
            valueColor: .investment,
            detail: DayFormat.relative(item.transfer.date, today: today),
            accessibilityLabel: accessibilityText
        ) {
            AssetTransferIcon()
        }
    }

    /// "Trasferimento VWCE".
    private var title: String {
        String(localized: "Trasferimento \(item.fromAsset.shortName)")
    }

    /// "Broker → Wallet", con la nota se c'è.
    private var subtitle: String {
        [item.accountsTitle, item.transfer.note].compactMap(\.self).joined(separator: " · ")
    }

    private var quantityText: String {
        String(localized: "\(AssetUnitsFormat.quantity(item.transfer.quantity)) quote")
    }

    /// "Trasferimento, VWCE, 4 quote, da Broker a Wallet, Oggi".
    private var accessibilityText: String {
        let parts: [String?] = [
            String(localized: "Trasferimento"),
            item.fromAsset.shortName,
            quantityText,
            String(localized: "da \(item.fromAccountName) a \(item.toAccountName)"),
            DayFormat.relative(item.transfer.date, today: today),
            item.transfer.note,
        ]
        return parts.compactMap(\.self).joined(separator: ", ")
    }
}

/// Riga di un movimento: operazione, trasferimento, acquisto, vendita o trasferimento di asset.
public struct MovementRow: View {
    private let item: MovementListItem
    private let today: Day
    private let account: AccountID?
    private let titleRelativeToAccount: Bool

    /// `account`: conto di riferimento per il segno dei trasferimenti, vedi `TransferRow`. Con
    /// `titleRelativeToAccount` anche il titolo dei trasferimenti è visto da quel conto, come nel tab Conti.
    public init(item: MovementListItem, today: Day, account: AccountID? = nil, titleRelativeToAccount: Bool = false) {
        self.item = item
        self.today = today
        self.account = account
        self.titleRelativeToAccount = titleRelativeToAccount
    }

    public var body: some View {
        switch item {
        case .operation(let operation):
            OperationRow(item: operation, today: today)
        case .transfer(let transfer):
            TransferRow(item: transfer, today: today, account: account, titleRelativeToAccount: titleRelativeToAccount)
        case .assetTrade(let trade):
            AssetTradeMovementRow(item: trade, today: today)
        case .assetTransfer(let transfer):
            AssetTransferMovementRow(item: transfer, today: today)
        }
    }
}

// MARK: Azioni sulle righe

public extension View {
    /// Le azioni di una riga di movimento, uguali in tutti gli elenchi (PIANO-GRAFICA § 2.5): scorrimento a
    /// sinistra per Modifica, a destra per Elimina, e menu contestuale con le stesse voci. Eliminare chiede
    /// sempre conferma: `pendingDeletion` è dell'elenco, così anche ⌫ su Mac può aprire la conferma di una riga.
    func movementActions(
        _ id: MovementID,
        pendingDeletion: Binding<MovementID?>,
        onDelete: @escaping () -> Void
    ) -> some View {
        modifier(MovementActions(id: id, pendingDeletion: pendingDeletion, onDelete: onDelete))
    }

    /// L'avviso di un'eliminazione non riuscita, sull'elenco e non sulla riga, che intanto può sparire.
    func movementDeletionAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Eliminazione non riuscita",
            isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } }),
            presenting: message.wrappedValue
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { text in
            Text(verbatim: text)
        }
    }
}

private struct MovementActions: ViewModifier {
    let id: MovementID
    @Binding var pendingDeletion: MovementID?
    let onDelete: () -> Void
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                // Senza ruolo distruttivo: la riga deve restare finché non arriva la conferma.
                Button("Elimina", systemImage: "trash") { pendingDeletion = id }
                    .tint(.red)
            }
            .swipeActions(edge: .leading) {
                Button("Modifica", systemImage: "pencil", action: edit)
                    .tint(.accentColor)
            }
            .contextMenu {
                Button("Modifica", systemImage: "pencil", action: edit)
                Button("Elimina", systemImage: "trash", role: .destructive) { pendingDeletion = id }
            }
            // Sulla riga e non sull'elenco: su iOS 26 la conferma è un popover che punta al movimento da eliminare.
            .confirmationDialog(title, isPresented: isConfirming, titleVisibility: .visible) {
                Button("Elimina", role: .destructive, action: onDelete)
            }
    }

    private func edit() {
        router.editor = EditorRequest(editing: id)
    }

    private var isConfirming: Binding<Bool> {
        Binding(
            get: { pendingDeletion == id },
            set: { isPresented in
                if !isPresented, pendingDeletion == id {
                    pendingDeletion = nil
                }
            }
        )
    }

    private var title: LocalizedStringKey {
        switch id {
        case .operation: "Eliminare questa operazione?"
        case .transfer, .assetTransfer: "Eliminare questo trasferimento?"
        case .assetTrade: "Eliminare questo movimento?"
        }
    }
}
