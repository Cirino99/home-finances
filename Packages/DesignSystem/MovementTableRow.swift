import Core
import SwiftUI

/// Numero, entrate e uscite di un elenco di movimenti: i risultati di una ricerca, le righe selezionate, il mese di
/// un conto (MIGLIORIE-GRAFICHE M2, M5). Come i totali del mese (§ 6.4), acquisti e vendite di asset contano tra
/// uscite ed entrate; i trasferimenti no, né tra conti né di quote.
public struct MovementTotals: Equatable, Sendable {
    public let count: Int
    public let income: Int64
    public let expense: Int64

    public init(_ items: [MovementListItem]) {
        count = items.count
        var income: Int64 = 0
        var expense: Int64 = 0
        for item in items {
            if case .transfer = item { continue }
            guard case let amount? = item.signedAmount(for: nil) else { continue }
            if amount >= 0 { income += amount } else { expense -= amount }
        }
        self.income = income
        self.expense = expense
    }
}

/// Una riga delle tabelle dei movimenti del Mac (MIGLIORIE-GRAFICHE M2, M5): i valori delle colonne, anche per
/// ordinarle. Con un conto di riferimento i trasferimenti hanno titolo e segno visti da quel conto, come
/// nell'estratto conto ("Verso Risparmi −200,00 €").
public struct MovementTableRow: Identifiable {
    public let item: MovementListItem
    public let date: Day
    public let description: String
    public let category: String
    public let account: String
    /// Con il segno per operazioni, acquisti, vendite e, con un conto di riferimento, trasferimenti; senza segno
    /// i trasferimenti visti da fuori, che non cambiano il totale (§ 8.3).
    public let amount: Int64
    public let amountText: String
    public let amountColor: Color

    public var id: MovementID { item.id }

    /// Solo le operazioni hanno una categoria vera; gli altri mostrano il loro tipo, in grigio.
    public var isOperation: Bool {
        if case .operation = item { true } else { false }
    }

    public init(_ item: MovementListItem, account reference: AccountID? = nil) {
        self.item = item
        date = item.date
        switch item {
        case .operation(let operation):
            let value = operation.operation
            description = value.note ?? operation.category.name
            category = operation.category.name
            account = operation.accountName
            amount = value.kind == .income ? value.amount : -value.amount
            amountText = MoneyFormat.string(amount: value.amount, kind: value.kind, currency: value.currency)
            amountColor = value.kind.color
        case .transfer(let transfer):
            let value = transfer.transfer
            description = reference == nil ? transfer.title : transfer.title(for: reference)
            category = String(localized: "Trasferimento")
            account = "—"
            if let signed = value.signedAmount(for: reference) {
                amount = signed
                amountText = MoneyFormat.string(minorUnits: signed, currency: value.currency, signed: true)
            } else {
                amount = value.amount
                amountText = MoneyFormat.string(minorUnits: value.amount, currency: value.currency)
            }
            amountColor = .transfer
        case .assetTrade(let trade):
            let quantity = AssetUnitsFormat.quantity(trade.trade.quantity)
            description = String(localized: "\(String(localized: trade.trade.kind.title)) \(trade.asset.symbol) · \(quantity) quote")
            category = String(localized: "Investimento")
            account = trade.accountName
            amount = trade.signedAmount
            amountText = MoneyFormat.string(minorUnits: trade.signedAmount, currency: trade.asset.currency, signed: true)
            amountColor = .investment
        case .assetTransfer(let transfer):
            description = String(localized: "Trasferimento \(transfer.fromAsset.shortName)")
            category = String(localized: "Investimento")
            account = "\(transfer.fromAccountName) → \(transfer.toAccountName)"
            amount = 0
            amountText = String(localized: "\(AssetUnitsFormat.quantity(transfer.transfer.quantity)) quote")
            amountColor = .investment
        }
    }
}
