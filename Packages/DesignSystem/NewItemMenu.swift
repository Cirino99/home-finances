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

public extension EnvironmentValues {
    /// Vero quando "Nuovo movimento" sta nell'accessorio della tab bar (iPhone, MIGLIORIE-GRAFICHE G1):
    /// le toolbar non ripetono il menu "+", così ogni azione ha un solo posto.
    @Entry var isNewItemInTabAccessory = false
}

/// Il menu "+" nella toolbar, dove non c'è l'accessorio della tab bar (iPad a tutto schermo e Mac).
public struct NewItemToolbarItem: ToolbarContent {
    private let onNewTransfer: (() -> Void)?
    @Environment(\.isNewItemInTabAccessory) private var isInTabAccessory

    public init(onNewTransfer: (() -> Void)? = nil) {
        self.onNewTransfer = onNewTransfer
    }

    public var body: some ToolbarContent {
        if !isInTabAccessory {
            ToolbarItem(placement: .primaryAction) {
                NewItemMenu(onNewTransfer: onNewTransfer)
            }
        }
    }
}

#if os(iOS)
/// "Nuovo movimento" sotto il contenuto, accanto alla tab bar (MIGLIORIE-GRAFICHE G1): raggiungibile col
/// pollice e visibile da ogni tab. Un tocco apre una nuova operazione; con la pressione prolungata un menu
/// propone entrata, uscita o trasferimento. Acquisti e vendite partono da un conto, quindi restano nel suo dettaglio.
public struct NewItemAccessory: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    public init() {}

    public var body: some View {
        Menu {
            Button("Nuova entrata", systemImage: "plus.circle") { router.newOperation(kind: .income) }
            Button("Nuova uscita", systemImage: "minus.circle") { router.newOperation(kind: .expense) }
            Button("Nuovo trasferimento", systemImage: "arrow.left.arrow.right") { router.newTransfer() }
        } label: {
            // Con la tab bar ridotta l'accessorio sta in linea e ha poco spazio: basta "Nuovo".
            Label(placement == .inline ? "Nuovo" : "Nuovo movimento", systemImage: "plus")
                .font(.headline)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        } primaryAction: {
            router.newOperation()
        }
        .accessibilityLabel("Nuovo movimento")
        .accessibilityHint("Tieni premuto per scegliere entrata, uscita o trasferimento")
    }
}
#endif
