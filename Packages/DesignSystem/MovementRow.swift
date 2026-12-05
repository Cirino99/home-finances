import Core
import SwiftUI

/// Riga di un trasferimento negli elenchi (§ 8.8).
public struct TransferRow: View {
    private let item: TransferListItem
    private let today: Day
    private let account: AccountID?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// `account` è il conto di riferimento, per esempio quello filtrato: l'importo prende il segno
    /// rispetto a quel conto. Senza, il trasferimento non ha segno (§ 8.3).
    public init(item: TransferListItem, today: Day, account: AccountID? = nil) {
        self.item = item
        self.today = today
        self.account = account
    }

    public var body: some View {
        // Con le dimensioni di accessibilità il testo non ci sta su una riga: si impila.
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            TransferIcon()
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.title)
                    .lineLimit(isLarge ? nil : 1)
                if let note = item.transfer.note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(isLarge ? 3 : 1)
                }
            }
            if !isLarge {
                Spacer()
            }
            VStack(alignment: isLarge ? .leading : .trailing, spacing: 2) {
                Text(amountText)
                    .monospacedDigit()
                    .foregroundStyle(Color.transfer)
                Text(DayFormat.relative(item.transfer.date, today: today))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(item: AssetTradeListItem, today: Day) {
        self.item = item
        self.today = today
    }

    public var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            AssetTradeIcon()
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .lineLimit(isLarge ? nil : 1)
                Text(verbatim: subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(isLarge ? 3 : 1)
            }
            if !isLarge {
                Spacer()
            }
            VStack(alignment: isLarge ? .leading : .trailing, spacing: 2) {
                Text(amountText)
                    .monospacedDigit()
                    .foregroundStyle(Color.investment)
                Text(DayFormat.relative(item.trade.date, today: today))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 34

    public init(item: AssetTransferListItem, today: Day) {
        self.item = item
        self.today = today
    }

    public var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Image(systemName: "arrow.left.arrow.right")
                .font(.body)
                .foregroundStyle(.white)
                .frame(width: iconSize, height: iconSize)
                .background(Color.investment, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .lineLimit(isLarge ? nil : 1)
                Text(verbatim: subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(isLarge ? 3 : 1)
            }
            if !isLarge {
                Spacer()
            }
            VStack(alignment: isLarge ? .leading : .trailing, spacing: 2) {
                Text(verbatim: quantityText)
                    .monospacedDigit()
                    .foregroundStyle(Color.investment)
                Text(DayFormat.relative(item.transfer.date, today: today))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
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

    /// `account`: conto di riferimento per il segno dei trasferimenti, vedi `TransferRow`.
    public init(item: MovementListItem, today: Day, account: AccountID? = nil) {
        self.item = item
        self.today = today
        self.account = account
    }

    public var body: some View {
        switch item {
        case .operation(let operation):
            OperationRow(item: operation, today: today)
        case .transfer(let transfer):
            TransferRow(item: transfer, today: today, account: account)
        case .assetTrade(let trade):
            AssetTradeMovementRow(item: trade, today: today)
        case .assetTransfer(let transfer):
            AssetTransferMovementRow(item: transfer, today: today)
        }
    }
}
