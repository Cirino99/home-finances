import Core
import DesignSystem
import OperationEditorFeature
import SwiftUI

/// Tab Conti (§ 8.7). `router.accountsPath` è l'unica fonte del percorso, come nello Storico (§ 7.3):
/// su iPhone è lo stack, su iPad e Mac il primo elemento è il conto selezionato.
public struct AccountsView: View {
    private let repositories: AccountsRepositories
    @Environment(AppRouter.self) private var router

    public init(
        operations: any OperationRepository,
        transfers: any TransferRepository,
        movements: any MovementRepository,
        assets: any AssetRepository,
        instruments: any InstrumentRepository
    ) {
        repositories = AccountsRepositories(
            operations: operations, transfers: transfers, movements: movements, assets: assets, instruments: instruments
        )
    }

    public var body: some View {
        @Bindable var router = router
        SplitNavigation(
            path: $router.accountsPath,
            placeholder: "Seleziona un conto",
            placeholderSymbol: "building.columns"
        ) { selection in
            AccountsListView(repositories: repositories, selection: selection)
        } destination: { route in
            AccountsDestination(route: route, repositories: repositories)
        }
    }
}

/// Ciò che apre una route di Conti: un conto, i suoi movimenti, un movimento, un asset, l'anagrafica degli
/// strumenti. La stessa nel tab Conti e nella finestra del Mac (MIGLIORIE-GRAFICHE M1).
struct AccountsDestination: View {
    let route: AccountsRoute
    let repositories: AccountsRepositories
    @Environment(AppRouter.self) private var router

    var body: some View {
        switch route {
        case .account(let id):
            AccountDetailView(accountID: id, repositories: repositories)
        case .movements(let id, let kind):
            AccountMovementsView(accountID: id, kind: kind, repositories: repositories)
        case .instruments:
            InstrumentsView(instruments: repositories.instruments)
        case .instrument(let id):
            InstrumentDetailView(instrumentID: id, instruments: repositories.instruments) {
                router.accountsPath.removeAll { $0 == route }
            }
        case .operation(let id):
            OperationDetailView(id: id, operations: repositories.operations) {
                router.accountsPath.removeAll { $0 == route }
            }
        case .transfer(let id):
            TransferDetailView(id: id, transfers: repositories.transfers) {
                router.accountsPath.removeAll { $0 == route }
            }
        case .asset(let id):
            AssetDetailView(assetID: id, repositories: repositories) {
                router.accountsPath.removeAll { $0 == route }
            }
        case .assetTrade(let id):
            AssetTradeDetailView(id: id, assets: repositories.assets) {
                router.accountsPath.removeAll { $0 == route }
            }
        case .assetTransfer(let id):
            AssetTransferDetailView(id: id, assets: repositories.assets) {
                router.accountsPath.removeAll { $0 == route }
            }
        }
    }
}

#if os(macOS)
/// Un conto, o l'anagrafica degli strumenti, scelto nella sidebar del Mac (MIGLIORIE-GRAFICHE M1): il primo elemento
/// di `router.accountsPath` è la voce della sidebar, il resto si apre nello stesso stack con "Indietro".
public struct MacAccountsView: View {
    private let repositories: AccountsRepositories
    @Environment(AppRouter.self) private var router
    /// Le pagine lasciate con ‹, da riaprire con › (M5): si svuota quando se ne apre una nuova.
    @State private var forward: [AccountsRoute] = []
    @State private var isMovingThroughHistory = false

    public init(
        operations: any OperationRepository,
        transfers: any TransferRepository,
        movements: any MovementRepository,
        assets: any AssetRepository,
        instruments: any InstrumentRepository
    ) {
        repositories = AccountsRepositories(
            operations: operations, transfers: transfers, movements: movements, assets: assets, instruments: instruments
        )
    }

    public var body: some View {
        if let root = router.accountsPath.first {
            NavigationStack(path: stackPath) {
                page(root)
                    .navigationDestination(for: AccountsRoute.self) { route in
                        page(route)
                    }
            }
            .id(root)
            .onChange(of: router.accountsPath) {
                // Una pagina aperta da un clic, e non con le frecce, cancella le pagine da riaprire.
                if isMovingThroughHistory {
                    isMovingThroughHistory = false
                } else {
                    forward = []
                }
            }
        } else {
            ContentUnavailableView("Seleziona un conto", systemImage: "building.columns")
        }
    }

    /// Il conto nella sua vista del Mac (M5); il resto come nel tab Conti. Niente "Indietro" con il testo: le frecce
    /// di cronologia ‹ ›, come nel Finder, con ⌘[ e ⌘].
    @ViewBuilder
    private func page(_ route: AccountsRoute) -> some View {
        Group {
            if case .account(let id) = route {
                MacAccountView(accountID: id, repositories: repositories)
            } else {
                AccountsDestination(route: route, repositories: repositories)
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button("Indietro", systemImage: "chevron.left", action: goBack)
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(router.accountsPath.count < 2)
                Button("Avanti", systemImage: "chevron.right", action: goForward)
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(forward.isEmpty)
            }
        }
    }

    private func goBack() {
        guard router.accountsPath.count > 1 else { return }
        isMovingThroughHistory = true
        forward.append(router.accountsPath.removeLast())
    }

    private func goForward() {
        guard let next = forward.popLast() else { return }
        isMovingThroughHistory = true
        router.accountsPath.append(next)
    }

    /// Ciò che si è aperto sopra la voce della sidebar.
    private var stackPath: Binding<[AccountsRoute]> {
        Binding(
            get: { Array(router.accountsPath.dropFirst()) },
            set: { newPath in
                if let root = router.accountsPath.first {
                    router.accountsPath = [root] + newPath
                }
            }
        )
    }
}
#endif

/// Elimina un movimento da un elenco del tab Conti (PIANO-GRAFICA § 2.5): come nello Storico, chiude prima
/// il suo dettaglio, se è aperto, perché non avrebbe più nulla da mostrare.
@MainActor
func deleteMovement(
    _ id: MovementID,
    deleter: MovementDeleter,
    router: AppRouter,
    onFailure: @escaping @MainActor (String) -> Void
) {
    let route = AccountsRoute(id)
    router.accountsPath.removeAll { $0 == route }
    Task {
        do {
            try await deleter.delete(id)
        } catch {
            onFailure(MovementDeleter.failureMessage(for: error, of: id))
        }
    }
}

/// Riga che apre `route` nel tab Conti. Su Mac il dettaglio non ha uno stack: la route si aggiunge al percorso.
struct AccountsRouteRow<Content: View>: View {
    let route: AccountsRoute
    let isSelectable: Bool
    @ViewBuilder let content: Content
    @Environment(AppRouter.self) private var router

    var body: some View {
        RouteRow(route: route, isSelectable: isSelectable, open: { router.accountsPath.append($0) }) {
            content
        }
    }
}

/// Elenco del tab Conti: con selezione nella colonna di una split view, senza in uno stack.
typealias AccountsList<Content: View> = SelectableList<AccountsRoute, Content>

// MARK: Elenco dei conti

/// Saldo totale (o patrimonio, con gli asset), conti attivi e conti archiviati con un saldo (§ 8.7).
struct AccountsListView: View {
    /// I mesi del grafico del patrimonio su iPhone e iPad (C2).
    static let chartMonthCount = 6

    let selection: Binding<AccountsRoute?>?
    @State private var model: AccountsModel
    @State private var netWorth: NetWorthModel
    @State private var showsArchived = false
    @State private var isShowingTooFewAccounts = false
    @Environment(AppRouter.self) private var router

    init(repositories: AccountsRepositories, selection: Binding<AccountsRoute?>?) {
        self.selection = selection
        _model = State(initialValue: AccountsModel(movements: repositories.movements, instruments: repositories.instruments))
        _netWorth = State(initialValue: NetWorthModel(monthCount: Self.chartMonthCount, movements: repositories.movements))
    }

    var body: some View {
        AccountsList(selection: selection) {
            if let currency = model.currency {
                // Patrimonio con l'andamento degli ultimi 6 mesi, poi liquidità e investimenti (MIGLIORIE-GRAFICHE C2).
                Section {
                    NetWorthCard(
                        title: model.hasAssets ? String(localized: "Patrimonio totale") : String(localized: "Saldo totale"),
                        amount: model.netWorth,
                        trend: netWorth.trend,
                        monthCount: Self.chartMonthCount,
                        currency: currency,
                        figures: model.hasAssets
                            ? [
                                NetWorthCard.Figure(String(localized: "Liquidità"), amount: model.total),
                                NetWorthCard.Figure(String(localized: "Investimenti"), amount: model.totalAssets),
                            ]
                            : []
                    )
                }
            }
            if !model.activeBalances.isEmpty {
                Section("Conti") {
                    ForEach(model.activeBalances) { balance in
                        row(balance)
                    }
                }
            }
            if let currency = model.currency {
                if model.hasAssets {
                    investmentsSection(currency: currency)
                } else {
                    // L'anagrafica degli strumenti, con i prezzi che valgono per tutti i conti (PIANO-ANAGRAFICA-ASSET § 2.5).
                    // Senza asset resta raggiungibile da sola, per creare strumenti prima del primo acquisto.
                    Section {
                        AccountsRouteRow(route: .instruments, isSelectable: selection != nil) {
                            Label("Strumenti finanziari", systemImage: "chart.line.uptrend.xyaxis")
                        }
                    }
                }
            }
            if !model.archivedBalances.isEmpty {
                // Non `Section(isExpanded:)`: su iOS si apre e chiude solo con lo stile `.sidebar`,
                // e con quello predefinito la sezione resterebbe chiusa per sempre.
                Section {
                    if showsArchived {
                        ForEach(model.archivedBalances) { balance in
                            row(balance)
                        }
                    }
                } header: {
                    Button {
                        withAnimation { showsArchived.toggle() }
                    } label: {
                        HStack {
                            Text("Archiviati")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .rotationEffect(.degrees(showsArchived ? 90 : 0))
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(showsArchived ? "Aperta" : "Chiusa")
                    .accessibilityHint("Mostra o nasconde i conti archiviati con un saldo")
                }
            }
        }
        .overlay {
            if model.loadFailed, model.balances.isEmpty {
                ContentUnavailableView(
                    "Dati non disponibili",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Non è stato possibile caricare i conti.")
                )
            }
        }
        .navigationTitle("Conti")
        #if os(iOS)
        // Come lo Storico: titolo grande ma fisso nella barra, uguale in tutte le sezioni (§ 9).
        .toolbarTitleDisplayMode(.inlineLarge)
        #endif
        .toolbar {
            // Accanto al "+": con `.secondaryAction` su Mac finirebbe al centro della toolbar.
            // Prima nel codice, quindi a sinistra, anche quando il "+" è quello del dettaglio.
            ToolbarItem(placement: .primaryAction) {
                Button("Gestisci conti", systemImage: "slider.horizontal.3") {
                    router.isAccountManagementPresented = true
                }
            }
            if !detailShowsNewItemMenu {
                NewItemToolbarItem {
                    if model.canTransfer {
                        router.newTransfer()
                    } else {
                        isShowingTooFewAccounts = true
                    }
                }
            }
        }
        .tooFewAccountsAlert(isPresented: $isShowingTooFewAccounts)
        .task { await model.observeBalances() }
        .task { await model.observeInstruments() }
        .task { await netWorth.observeHistory() }
    }

    /// Valore, profitto e strumenti (MIGLIORIE-GRAFICHE C4): solo con almeno un asset.
    private func investmentsSection(currency: String) -> some View {
        Section("Investimenti") {
            AmountRow(title: "Valore", amount: model.totalAssets, currency: currency, signed: false)
            LabeledContent("Profitto") {
                Text(gainText(currency: currency))
                    .monospacedDigit()
                    // Il segno c'è sempre: il colore non è l'unica informazione (§ 9).
                    .foregroundStyle(model.investmentGain < 0 ? Color.expense : model.investmentGain > 0 ? Color.income : Color.primary)
            }
            AccountsRouteRow(route: .instruments, isSelectable: selection != nil) {
                LabeledContent {
                    Text(model.instrumentCount, format: .number)
                } label: {
                    Label("Strumenti", systemImage: "chart.line.uptrend.xyaxis")
                }
            }
        }
    }

    /// "+962,00 € · +9,4%".
    private func gainText(currency: String) -> String {
        let amount = MoneyFormat.string(minorUnits: model.investmentGain, currency: currency, signed: true)
        guard let fraction = model.investmentGainFraction else { return amount }
        let percent = fraction.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always()))
        return "\(amount) · \(percent)"
    }

    /// Con elenco e dettaglio affiancati (iPad e Mac) le toolbar si vedono insieme, e su Mac sono
    /// una sola: se il dettaglio mostra un conto attivo, il suo "+" basta, e parte già da quel conto.
    private var detailShowsNewItemMenu: Bool {
        guard selection != nil, case .account(let id) = router.accountsPath.last else { return false }
        return model.activeBalances.contains { $0.account.id == id }
    }

    private func row(_ balance: AccountBalance) -> some View {
        AccountsRouteRow(route: .account(balance.account.id), isSelectable: selection != nil) {
            AccountBalanceRow(balance: balance)
        }
    }
}

// MARK: Dettaglio del conto

/// Saldo del conto, asset e movimenti del conto: gli ultimi 10 con i filtri a pillola, e "Mostra tutti" nello
/// stesso stack di Conti (§ 8.7, MIGLIORIE-GRAFICHE C1).
struct AccountDetailView: View {
    @State private var model: AccountDetailModel
    /// Il saldo, o il patrimonio, del conto negli ultimi 6 mesi (MIGLIORIE-GRAFICHE C2).
    @State private var netWorth: NetWorthModel
    @State private var movements: AccountMovementsModel
    @State private var isShowingTooFewAccounts = false
    @State private var pendingDeletion: MovementID?
    @State private var deleteError: String?
    @Environment(AppRouter.self) private var router
    /// Su iPhone "Nuovo movimento" sta sotto il contenuto: la toolbar non ripete il "+" (G1).
    @Environment(\.isNewItemInTabAccessory) private var isNewItemInTabAccessory
    private let deleter: MovementDeleter

    init(accountID: AccountID, repositories: AccountsRepositories) {
        deleter = repositories.deleter
        _netWorth = State(initialValue: NetWorthModel(
            account: accountID, monthCount: AccountsListView.chartMonthCount, movements: repositories.movements
        ))
        _model = State(initialValue: AccountDetailModel(
            accountID: accountID, movements: repositories.movements, assets: repositories.assets
        ))
        _movements = State(initialValue: AccountMovementsModel(
            accountID: accountID, movements: repositories.movements, pageSize: AccountMovementsModel.detailLimit
        ))
    }

    @State private var showsClosedAssets = false

    var body: some View {
        Group {
            if let balance = model.balance {
                details(balance)
                    .appListStyle()
            } else if model.isMissing {
                ContentUnavailableView("Conto non disponibile", systemImage: "exclamationmark.triangle")
            } else if model.loadFailed {
                ContentUnavailableView(
                    "Dati non disponibili",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Non è stato possibile caricare il conto.")
                )
            } else {
                ProgressView()
            }
        }
        // Mai vuoto, nemmeno durante il caricamento o se il conto non c'è più (HIG, VoiceOver).
        .navigationTitle(model.balance?.account.name ?? String(localized: "Conto"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { toolbarContent }
        .tooFewAccountsAlert(isPresented: $isShowingTooFewAccounts)
        .movementDeletionAlert($deleteError)
        .task { await model.observeBalance() }
        .task(id: movements.query) { await movements.observe() }
        .task { await model.observeHoldings() }
        .task { await model.observeMonthTotals() }
        .task { await netWorth.observeHistory() }
    }

    private func figures(_ balance: AccountBalance) -> [NetWorthCard.Figure] {
        var figures: [NetWorthCard.Figure] = []
        if let totals = model.monthTotals {
            let month = DayFormat.periodName(.month(model.today.yearMonth))
            figures.append(NetWorthCard.Figure(String(localized: "Entrate di \(month)"), amount: totals.income, color: .income))
            figures.append(NetWorthCard.Figure(String(localized: "Uscite di \(month)"), amount: totals.expense, color: .expense))
        }
        if balance.hasAssets {
            figures.append(NetWorthCard.Figure(String(localized: "Liquidità"), amount: balance.balance))
            figures.append(NetWorthCard.Figure(String(localized: "Investimenti"), amount: balance.assetsValue))
        }
        return figures
    }

    private func details(_ balance: AccountBalance) -> some View {
        List {
            Section {
                // Lo stesso riquadro dell'elenco dei conti, con la linea del conto e sotto entrate e uscite del mese
                // (MIGLIORIE-GRAFICHE C2); con asset anche liquidità e investimenti.
                NetWorthCard(
                    title: balance.hasAssets ? String(localized: "Patrimonio") : String(localized: "Saldo"),
                    amount: balance.netWorth,
                    trend: netWorth.trend,
                    monthCount: AccountsListView.chartMonthCount,
                    currency: balance.account.currency,
                    figures: figures(balance)
                )
                if balance.account.isArchived {
                    Label("Conto archiviato", systemImage: "archivebox")
                        .foregroundStyle(.secondary)
                }
            }
            if !model.holdings.isEmpty {
                assetsSection
            }
            AccountMovementSections(
                model: movements,
                pendingDeletion: $pendingDeletion,
                deleter: deleter,
                deleteError: $deleteError
            )
            if movements.hasMore {
                Section {
                    Button {
                        router.accountsPath.append(.movements(model.accountID, movements.filter.kind))
                    } label: {
                        Text("Mostra tutti")
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    /// Su iPhone (G1): "Trasferisci" da questo conto e, se il conto può avere asset, un menu con gli acquisti.
    /// "Nuovo movimento" sta sotto il contenuto. Su iPad e Mac il "+" delle altre sezioni, con gli asset del conto.
    /// Solo per un conto attivo: gli editor propongono solo conti attivi.
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if model.showsTransferButton {
            if isNewItemInTabAccessory {
                ToolbarItem(placement: .primaryAction) {
                    Button("Trasferisci", systemImage: "arrow.left.arrow.right", action: transfer)
                }
                if model.showsAssetActions {
                    ToolbarItem(placement: .primaryAction) {
                        Menu("Altre azioni", systemImage: "ellipsis") {
                            Button("Compra asset", systemImage: AssetTradeKind.buy.symbolName) {
                                router.newTrade(.buy, account: model.accountID)
                            }
                            Button("Aggiungi asset posseduto", systemImage: AssetTradeKind.opening.symbolName) {
                                router.newTrade(.opening, account: model.accountID)
                            }
                        }
                    }
                }
            } else {
                ToolbarItem(placement: .primaryAction) {
                    NewItemMenu(account: model.accountID, showsAssetActions: model.showsAssetActions, onNewTransfer: transfer)
                }
            }
        }
    }

    /// Da questo conto; con meno di due conti attivi propone di aggiungerne uno (§ 8.7).
    private func transfer() {
        if model.canTransfer {
            router.newTransfer(from: model.accountID)
        } else {
            isShowingTooFewAccounts = true
        }
    }

    /// Asset posseduti); quelli chiusi o archiviati dietro "Mostra chiusi" (§ 8.9).
    private var assetsSection: some View {
        Section {
            ForEach(model.openHoldings) { holding in
                AccountsRouteRow(route: .asset(holding.id), isSelectable: false) {
                    AssetHoldingRow(holding: holding)
                }
            }
            if showsClosedAssets {
                ForEach(model.closedHoldings) { holding in
                    AccountsRouteRow(route: .asset(holding.id), isSelectable: false) {
                        AssetHoldingRow(holding: holding)
                    }
                }
            }
            if !model.closedHoldings.isEmpty {
                Button(showsClosedAssets ? "Nascondi chiusi" : "Mostra chiusi") {
                    withAnimation { showsClosedAssets.toggle() }
                }
            }
        } header: {
            Text("Asset")
        }
    }
}

/// Riga di riepilogo sotto un saldo in evidenza: liquidità e investimenti (§ 8.7).
/// Gli investimenti senza segno: il loro valore non è mai negativo (PIANO-GRAFICA § 2.4).
struct AmountRow: View {
    let title: LocalizedStringKey
    let amount: Int64
    let currency: String
    var signed = true

    var body: some View {
        LabeledContent(title) {
            Text(MoneyFormat.string(minorUnits: amount, currency: currency, signed: signed))
                .monospacedDigit()
                .foregroundStyle(amount < 0 ? Color.expense : Color.primary)
        }
    }
}

// MARK: Componenti

/// Un conto nell'elenco (§ 8.7, MIGLIORIE-GRAFICHE C3): icona del tipo, nome e tipo sotto; a destra il saldo.
/// Con asset a destra c'è il valore complessivo, e sotto il nome anche la liquidità ("Broker · liquidità 1.230,00 €").
struct AccountBalanceRow: View {
    let balance: AccountBalance
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Con le dimensioni di accessibilità nome e saldo non stanno su una riga: si impilano (§ 9).
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            AccountIcon(balance.account)
            VStack(alignment: .leading, spacing: 2) {
                Text(balance.account.name)
                    .lineLimit(isLarge ? nil : 2)
                Text(subtitle)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if !isLarge {
                Spacer()
            }
            Text(amountText)
                .monospacedDigit()
                .foregroundStyle(amount < 0 ? Color.expense : Color.primary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    /// Il valore complessivo con asset, altrimenti il saldo.
    private var amount: Int64 {
        balance.hasAssets ? balance.netWorth : balance.balance
    }

    private var amountText: String {
        MoneyFormat.string(minorUnits: amount, currency: balance.account.currency, signed: true)
    }

    private var liquidityText: String {
        MoneyFormat.string(minorUnits: balance.balance, currency: balance.account.currency, signed: true)
    }

    private var subtitle: String {
        let kind = balance.account.kind.title
        return balance.hasAssets ? String(localized: "\(kind) · liquidità \(liquidityText)") : kind
    }

    private var accessibilityText: String {
        let name = balance.account.name
        let kind = balance.account.kind.title
        return if balance.hasAssets {
            String(localized: "\(name), \(kind), valore \(amountText), liquidità \(liquidityText)")
        } else {
            String(localized: "\(name), \(kind), saldo \(amountText)")
        }
    }
}

private extension View {
    /// "Trasferisci" con meno di due conti attivi (§ 8.7): si propone di aggiungerne uno.
    func tooFewAccountsAlert(isPresented: Binding<Bool>) -> some View {
        modifier(TooFewAccountsAlert(isPresented: isPresented))
    }
}

private struct TooFewAccountsAlert: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content.alert("Serve un altro conto", isPresented: $isPresented) {
            Button("Aggiungi un conto") { router.isAccountManagementPresented = true }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("Per trasferire servono almeno due conti attivi.")
        }
    }
}
