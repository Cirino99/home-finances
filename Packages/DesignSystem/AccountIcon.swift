import Core
import SwiftUI

/// L'icona del conto nelle righe: il simbolo del tipo nel colore del conto (MIGLIORIE-GRAFICHE C3).
public struct AccountIcon: View {
    private let account: Account

    public init(_ account: Account) {
        self.account = account
    }

    public var body: some View {
        CategoryIcon(symbol: account.kind.symbol, color: account.color)
    }
}

/// Il conto nei menu degli editor e dei trasferimenti: il simbolo del tipo e il nome, o un testo con il nome
/// (per esempio con il saldo accanto).
public struct AccountLabel: View {
    private let account: Account
    private let title: String?

    public init(_ account: Account, title: String? = nil) {
        self.account = account
        self.title = title
    }

    public var body: some View {
        Label {
            Text(verbatim: title ?? account.name)
        } icon: {
            Image(systemName: account.kind.symbol)
        }
    }
}
