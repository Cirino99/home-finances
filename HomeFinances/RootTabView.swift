import AccountsFeature
import AppSecurity
import Core
import DesignSystem
import HistoryFeature
import HomeFeature
import LockFeature
import OperationEditorFeature
import Persistence
import SettingsFeature
import SwiftUI

/// Navigazione principale (§ 7): i tab e gli editor, presentati una sola volta da qui.
struct RootTabView: View {
    let database: AppDatabase
    let store: DatabaseStore
    let appLock: AppLock
    @Bindable var router: AppRouter
    @SceneStorage("selectedTab") private var storedTab = AppTab.home
    @SceneStorage("historySegment") private var storedSegment = HistorySegment.operations
    @State private var savedCount = 0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    /// "Nuovo movimento" va nell'accessorio della tab bar solo con la tab bar in basso (iPhone, iPad stretto):
    /// con la sidebar dell'iPad e su Mac resta il "+" nella toolbar (MIGLIORIE-GRAFICHE G1).
    private var showsNewItemAccessory: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    /// Su iPhone e iPad i tab; sul Mac la finestra a colonne con la sidebar (MIGLIORIE-GRAFICHE M1).
    var body: some View {
        Group {
            #if os(macOS)
            MacMainView(database: database, router: router)
            #else
            tabs
            #endif
        }
        .environment(\.isNewItemInTabAccessory, showsNewItemAccessory)
        .environment(router)
        .sensoryFeedback(.success, trigger: savedCount)
        .sheet(item: $router.editor) { request in
            editor(for: request)
                .presentationSizing(.form)
                // L'overlay della radice non copre gli sheet (§ 9).
                .privacyCover(appLock.isPrivacyCovered)
        }
        // "Gestisci conti" dal tab Conti: la stessa schermata delle Impostazioni (§ 8.7).
        .sheet(isPresented: $router.isAccountManagementPresented) {
            NavigationStack {
                AccountsCatalogView(
                    repository: database.accounts,
                    transfers: database.transfers,
                    movements: database.movements
                )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fine") { router.isAccountManagementPresented = false }
                    }
                }
            }
            .sheetFrame()
            // Lo sheet è presentato da qui: non eredita l'ambiente impostato sul contenuto.
            .environment(router)
            .privacyCover(appLock.isPrivacyCovered)
        }
        // Modifica e rimozione di un conto dall'inspector, dal menu Conto e dalla sidebar del Mac (MIGLIORIE-GRAFICHE M5).
        .accountActions($router.accountAction, repository: database.accounts, transfers: database.transfers, movements: database.movements)
        .modifier(DataTransferPresenter(database: database, store: store, appLock: appLock, router: router))
        .onAppear {
            router.selectedTab = storedTab
            router.historySegment = storedSegment
        }
        .onChange(of: router.selectedTab) { _, tab in storedTab = tab }
        .onChange(of: router.historySegment) { _, segment in storedSegment = segment }
    }

    private var tabs: some View {
        TabView(selection: $router.selectedTab) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
                NavigationStack(path: $router.homePath) {
                    HomeView(
                        operations: database.operations,
                        transfers: database.transfers,
                        movements: database.movements,
                        accounts: database.accounts,
                        assets: database.assets
                    )
                    .toolbar {
                        #if os(iOS)
                        // Su Mac le Impostazioni hanno una propria finestra, con ⌘, (§ 7.4); sull'iPad largo stanno
                        // in fondo alla sidebar (MIGLIORIE-GRAFICHE § 1).
                        if horizontalSizeClass == .compact {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Impostazioni", systemImage: "gearshape") {
                                    router.isSettingsPresented = true
                                }
                            }
                        }
                        #endif
                        NewItemToolbarItem()
                    }
                }
            }
            Tab("Storico", systemImage: "list.bullet.rectangle", value: AppTab.history) {
                // Gestisce da sé stack e split view, a seconda dello spazio disponibile.
                HistoryView(
                    operations: database.operations,
                    transfers: database.transfers,
                    movements: database.movements,
                    categories: database.categories,
                    accounts: database.accounts,
                    assets: database.assets
                )
            }
            Tab("Conti", systemImage: "building.columns", value: AppTab.accounts) {
                // Come lo Storico, gestisce da sé stack e colonne.
                AccountsView(
                    operations: database.operations,
                    transfers: database.transfers,
                    movements: database.movements,
                    assets: database.assets,
                    instruments: database.instruments
                )
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        #if os(iOS)
        .tabViewBottomAccessory(isEnabled: showsNewItemAccessory) {
            NewItemAccessory()
        }
        // iPad largo: le Impostazioni in fondo alla sidebar, al posto dell'ingranaggio nella Home. Con la sidebar
        // chiusa nella barra in alto si riapre dal suo pulsante.
        .tabViewSidebarBottomBar {
            Button {
                router.isSettingsPresented = true
            } label: {
                Label("Impostazioni", systemImage: "gearshape")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal)
            .padding(.vertical, 12)
        }
        #endif
    }

    /// Un solo sheet per tutti gli editor (§ 7.3): la richiesta dice quale mostrare.
    @ViewBuilder
    private func editor(for request: EditorRequest) -> some View {
        // I modelli si costruiscono a ogni valutazione, ma `@State` tiene il primo: l'init si limita
        // a salvare i repository, e la lettura dei dati parte da `load()` nella vista.
        switch request {
        case .newTransfer(let account):
            TransferEditorView(
                model: TransferEditorModel(from: account, transfers: database.transfers, movements: database.movements),
                onSaved: { savedCount += 1 }
            )
        case .editTransfer(let id):
            TransferEditorView(
                model: TransferEditorModel(transferID: id, transfers: database.transfers, movements: database.movements),
                onSaved: { savedCount += 1 }
            )
        case .newTrade(let kind, let account, let asset):
            AssetTradeEditorView(
                model: AssetTradeEditorModel(
                    kind: kind, account: account, asset: asset, assets: database.assets, instruments: database.instruments,
                    movements: database.movements
                ),
                onSaved: { savedCount += 1 }
            )
        case .editTrade(let id):
            AssetTradeEditorView(
                model: AssetTradeEditorModel(
                    tradeID: id, assets: database.assets, instruments: database.instruments, movements: database.movements
                ),
                onSaved: { savedCount += 1 }
            )
        case .newAssetTransfer(let asset):
            AssetTransferEditorView(
                model: AssetTransferEditorModel(from: asset, assets: database.assets, movements: database.movements),
                onSaved: { savedCount += 1 }
            )
        case .editAssetTransfer(let id):
            AssetTransferEditorView(
                model: AssetTransferEditorModel(transferID: id, assets: database.assets, movements: database.movements),
                onSaved: { savedCount += 1 }
            )
        case .newInstrument:
            InstrumentEditorView(
                model: InstrumentEditorModel(instrumentID: nil, instruments: database.instruments),
                onSaved: { savedCount += 1 }
            )
        case .editInstrument(let id):
            InstrumentEditorView(
                model: InstrumentEditorModel(instrumentID: id, instruments: database.instruments),
                onSaved: { savedCount += 1 }
            )
        case .updateInstrumentPrice(let id):
            InstrumentPriceView(
                model: InstrumentPriceModel(instrumentID: id, instruments: database.instruments),
                onSaved: { savedCount += 1 }
            )
        case .new, .edit:
            OperationEditorView(
                model: OperationEditorModel(
                    request: request,
                    operations: database.operations,
                    categories: database.categories,
                    accounts: database.accounts
                ),
                onSaved: { savedCount += 1 }
            )
        }
    }
}
