import Core
import SwiftUI

/// Il menu "+" della toolbar (PIANO-GRAFICA § 2.2, decisione 4): lo stesso in Home, Storico e Conti,
/// così "+" vuol dire sempre "crea". Nel dettaglio di un conto attivo aggiunge gli asset, che partono da lì.
public struct NewItemMenu: View {
    private let account: AccountID?
    private let showsAssetActions: Bool
    private let onNewTransfer: (() -> Void)?
    @Environment(AppRouter.self) private var router

    /// - Parameters:
    ///   - account: conto da cui partono il trasferimento e, con `showsAssetActions`, gli asset.
    ///   - onNewTransfer: al posto dell'editor, per esempio per avvisare che servono due conti.
    public init(account: AccountID? = nil, showsAssetActions: Bool = false, onNewTransfer: (() -> Void)? = nil) {
        self.account = account
        self.showsAssetActions = showsAssetActions
        self.onNewTransfer = onNewTransfer
    }

    public var body: some View {
        Menu("Nuovo", systemImage: "plus") {
            Button("Nuova operazione", systemImage: "plus.circle") { router.newOperation() }
            Button("Nuovo trasferimento", systemImage: "arrow.left.arrow.right") {
                if let onNewTransfer {
                    onNewTransfer()
                } else {
                    router.newTransfer(from: account)
                }
            }
            if showsAssetActions, let account {
                Divider()
                Button("Compra asset", systemImage: AssetTradeKind.buy.symbolName) {
                    router.newTrade(.buy, account: account)
                }
                Button("Aggiungi asset posseduto", systemImage: AssetTradeKind.opening.symbolName) {
                    router.newTrade(.opening, account: account)
                }
            }
        }
    }
}
