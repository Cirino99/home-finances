#if os(macOS)
import Charts
import Core
import DesignSystem
import OperationEditorFeature
import SwiftUI

/// Il conto scelto nella sidebar del Mac (MIGLIORIE-GRAFICHE M5): in testa saldo, entrate e uscite del mese, poi il
/// grafico della liquidità degli ultimi 12 mesi e l'estratto conto in tabella, con la colonna Saldo. Per i conti con
/// asset, "Movimenti | Asset" nella toolbar. A destra l'inspector: il movimento o l'asset scelto, altrimenti il conto.
struct MacAccountView: View {
    private enum Tab: String {
        case movements
        case assets
    }

    @State private var ledger: AccountLedgerModel
    @State private var detail: AccountDetailModel
    @State private var selectedMovement: MovementID?
    @State private var selectedAsset: AssetID?
    @State private var showsClosedAssets = false
    @State private var movementSort = [KeyPathComparator(\MovementTableRow.date, order: .reverse)]
    @State private var assetSort = [KeyPathComparator(\AssetTableRow.name)]
    @State private var pendingDeletion: MovementID?
    @State private var deleteError: String?
    /// Ricordata per conto; Movimenti di default.
    @AppStorage private var tab: Tab
    /// Aperto la prima volta, poi come lo si lascia, come nei Movimenti (M1).
    @AppStorage("macInspectorIsPresented") private var isInspectorPresented = true
    @Environment(AppRouter.self) private var router
    private let repositories: AccountsRepositories

    init(accountID: AccountID, repositories: AccountsRepositories) {
        self.repositories = repositories
        _ledger = State(initialValue: AccountLedgerModel(accountID: accountID, movements: repositories.movements))
        _detail = State(initialValue: AccountDetailModel(
            accountID: accountID, movements: repositories.movements, assets: repositories.assets
        ))
        _tab = AppStorage(wrappedValue: .movements, "macAccountTab.\(accountID.rawValue.uuidString)")
    }

    private var accountID: AccountID { ledger.accountID }

    /// "Asset" solo per i conti che ne hanno, aperti o chiusi.
    private var showsAssetsTab: Bool {
        !detail.holdings.isEmpty
    }

    private var currentTab: Tab {
        showsAssetsTab ? tab : .movements
    }

    var body: some View {
        @Bindable var ledger = ledger
        Group {
            if let balance = detail.balance {
                VStack(spacing: 0) {
                    header(balance)
                    Divider()
                    switch currentTab {
                    case .movements: movementsTable(currency: balance.account.currency)
                    case .assets: assetsTable
                    }
                }
            } else if detail.isMissing {
                ContentUnavailableView("Conto non disponibile", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .navigationTitle(detail.balance?.account.name ?? String(localized: "Conto"))
        .searchable(text: $ledger.searchText, placement: .toolbar, prompt: "Cerca nel conto")
        .toolbar { toolbarContent }
        .inspector(isPresented: $isInspectorPresented) {
            inspector
                .inspectorColumnWidth(min: 260, ideal: 300, max: 400)
        }
        // Esc toglie la selezione, come un clic nello spazio vuoto della tabella.
        .onExitCommand {
            selectedMovement = nil
            selectedAsset = nil
        }
        .confirmationDialog(
            "Eliminare questo movimento?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible
        ) {
            Button("Elimina", role: .destructive) { deletePending() }
        }
        .movementDeletionAlert($deleteError)
        .task { await detail.observeBalance() }
        .task { await detail.observeHoldings() }
        .task(id: ledger.query) { await ledger.observeItems() }
        .task { await ledger.observeHistory() }
        .task { await ledger.observeSummary() }
    }

    // MARK: Testata e grafico

    private func header(_ balance: AccountBalance) -> some View {
        let currency = balance.account.currency
        let monthName = DayFormat.periodName(.month(ledger.today.yearMonth))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline, spacing: 28) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(balance.hasAssets ? "Valore totale" : "Saldo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(MoneyFormat.string(minorUnits: balance.netWorth, currency: currency, signed: true))
                        .font(.title.bold())
                        .monospacedDigit()
                        .foregroundStyle(balance.netWorth < 0 ? Color.expense : Color.primary)
                }
                .accessibilityElement(children: .combine)
                if let totals = ledger.monthTotals {
                    figure(String(localized: "Entrate di \(monthName)"), totals.income, color: .income, currency: currency)
                    figure(String(localized: "Uscite di \(monthName)"), totals.expense, color: .expense, currency: currency)
                }
                if balance.hasAssets {
                    figure(String(localized: "Liquidità"), balance.balance, color: balance.balance < 0 ? .expense : .primary, currency: currency)
                }
                Spacer()
            }
            chart(balance: balance, currency: currency)
        }
        .padding(16)
    }

    private func figure(_ title: String, _ value: Int64, color: Color, currency: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(MoneyFormat.string(minorUnits: value, currency: currency))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }

    /// La liquidità a fine mese: per i conti con asset si chiama così, per non sembrare in contrasto con il valore
    /// totale in testata (M5). Il valore degli asset nel tempo arriva con C2.
    @ViewBuilder
    private func chart(balance: AccountBalance, currency: String) -> some View {
        let points = ledger.chartPoints
        if !points.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(balance.hasAssets ? "Liquidità negli ultimi 12 mesi" : "Saldo negli ultimi 12 mesi")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Chart(points) { point in
                    AreaMark(
                        x: .value("Mese", point.month.firstDay.date(in: .current) ?? Date()),
                        y: .value("Saldo", Self.chartValue(point.balance))
                    )
                    .foregroundStyle(Color.accentColor.opacity(0.12))
                    LineMark(
                        x: .value("Mese", point.month.firstDay.date(in: .current) ?? Date()),
                        y: .value("Saldo", Self.chartValue(point.balance))
                    )
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel(DayFormat.monthTitle(point.month))
                    .accessibilityValue(MoneyFormat.string(minorUnits: point.balance, currency: currency))
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.abbreviated))
                    }
                }
                .frame(height: 120)
            }
        }
    }

    /// Charts non disegna `Decimal`: il saldo in valuta come `Double`, solo per il grafico.
    private static func chartValue(_ minorUnits: Int64) -> Double {
        (MinorUnits.decimal(minorUnits) as NSDecimalNumber).doubleValue
    }

    // MARK: Movimenti

    private func movementsTable(currency: String) -> some View {
        let rows = ledger.items.map { MovementTableRow($0, account: accountID) }.sorted(using: movementSort)
        return Table(rows, selection: movementSelection, sortOrder: $movementSort) {
            TableColumn("Data", value: \.date) { row in
                Text(ledger.isSearching ? DayFormat.long(row.date) : DayFormat.relative(row.date, today: ledger.today))
                    .monospacedDigit()
                    .onAppear {
                        if row.id == rows.last?.id { ledger.loadMore() }
                    }
            }
            .width(min: 70, ideal: 90)
            TableColumn("Descrizione", value: \.description) { row in
                Text(row.description).lineLimit(1)
            }
            .width(min: 120, ideal: 240)
            TableColumn("Categoria", value: \.category) { row in
                Text(row.category)
                    .foregroundStyle(row.isOperation ? Color.primary : Color.secondary)
                    .lineLimit(1)
            }
            .width(min: 80, ideal: 130)
            TableColumn("Importo", value: \.amount) { row in
                Text(row.amountText)
                    .monospacedDigit()
                    .foregroundStyle(row.amountColor)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 90, ideal: 110)
            // Il saldo dopo il movimento, come in un estratto conto. Vuoto per chi non cambia la liquidità.
            TableColumn("Saldo") { row in
                Text(ledger.balance(after: row.id).map { MoneyFormat.string(minorUnits: $0, currency: currency) } ?? "")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 90, ideal: 110)
        }
        .contextMenu(forSelectionType: MovementID.self) { ids in
            if let id = ids.first, ids.count == 1 {
                Button("Modifica…") { router.editor = EditorRequest(editing: id) }
                Divider()
                Button("Elimina…", role: .destructive) { pendingDeletion = id }
            }
        } primaryAction: { ids in
            if let id = ids.first { router.editor = EditorRequest(editing: id) }
        }
        .onDeleteCommand {
            if let selectedMovement { pendingDeletion = selectedMovement }
        }
        .overlay {
            if ledger.hasLoaded, ledger.items.isEmpty {
                if ledger.isSearching {
                    ContentUnavailableView.search(text: ledger.searchText)
                } else {
                    ContentUnavailableView("Nessun movimento", systemImage: "tray")
                }
            }
        }
    }

    private var movementSelection: Binding<MovementID?> {
        Binding(get: { selectedMovement }, set: { selectedMovement = $0 })
    }

    // MARK: Asset

    private var assetRows: [AssetTableRow] {
        let holdings = showsClosedAssets ? detail.holdings : detail.openHoldings
        return holdings.map(AssetTableRow.init).sorted(using: assetSort)
    }

    private var assetsTable: some View {
        VStack(spacing: 0) {
            Table(assetRows, selection: $selectedAsset, sortOrder: $assetSort) {
                TableColumn("Nome", value: \.name) { row in
                    Text(row.name).lineLimit(1)
                }
                .width(min: 120, ideal: 220)
                TableColumn("Quote", value: \.quantity) { row in
                    Text(row.quantityText)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 70, ideal: 90)
                TableColumn("Prezzo medio") { row in
                    Text(row.averageCostText)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 90, ideal: 110)
                TableColumn("Valore", value: \.value) { row in
                    Text(row.valueText)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 90, ideal: 110)
                TableColumn("Profitto", value: \.gain) { row in
                    Text(row.gainText)
                        .monospacedDigit()
                        .foregroundStyle(row.gain < 0 ? Color.expense : row.gain > 0 ? Color.income : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 110, ideal: 150)
            }
            .contextMenu(forSelectionType: AssetID.self) { ids in
                if let id = ids.first {
                    Button("Apri l'asset") { open(.asset(id)) }
                }
            } primaryAction: { ids in
                // Doppio clic o Invio: la pagina dell'asset al posto della tabella.
                if let id = ids.first { open(.asset(id)) }
            }
            Divider()
            HStack {
                Toggle("Mostra chiusi", isOn: $showsClosedAssets)
                    .toggleStyle(.checkbox)
                    .disabled(detail.closedHoldings.isEmpty)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    // MARK: Inspector

    @ViewBuilder
    private var inspector: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(inspectorTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, 16)
                .padding(.top, 12)
            if currentTab == .movements, let selectedMovement {
                movementDetail(selectedMovement)
                    .environment(\.movementDetailStyle, .inspector)
                    .id(selectedMovement)
            } else if currentTab == .assets, let holding = detail.holdings.first(where: { $0.id == selectedAsset }) {
                assetSummary(holding)
            } else {
                accountSummary
            }
        }
    }

    private var inspectorTitle: LocalizedStringKey {
        if currentTab == .movements, selectedMovement != nil { return "Movimento" }
        if currentTab == .assets, selectedAsset != nil { return "Asset" }
        return "Conto"
    }

    @ViewBuilder
    private func movementDetail(_ id: MovementID) -> some View {
        let deselect = { selectedMovement = nil }
        switch id {
        case .operation(let id):
            OperationDetailView(id: id, operations: repositories.operations, onDeleted: deselect)
        case .transfer(let id):
            TransferDetailView(id: id, transfers: repositories.transfers, onDeleted: deselect)
        case .assetTrade(let id):
            AssetTradeDetailView(id: id, assets: repositories.assets, onDeleted: deselect)
        case .assetTransfer(let id):
            AssetTransferDetailView(id: id, assets: repositories.assets, onDeleted: deselect)
        }
    }

    /// Senza selezione: i dettagli del conto, con le stesse azioni del menu Conto e della sidebar.
    private var accountSummary: some View {
        Form {
            if let balance = detail.balance {
                Section {
                    LabeledContent("Tipo") {
                        AccountLabel(balance.account, title: balance.account.kind.title)
                    }
                    LabeledContent("Valuta", value: balance.account.currency)
                    LabeledContent("Saldo iniziale") {
                        Text(MoneyFormat.string(minorUnits: balance.account.initialBalance, currency: balance.account.currency, signed: true))
                            .monospacedDigit()
                    }
                    LabeledContent("Movimenti", value: ledger.movementCount.formatted())
                    if balance.account.isArchived {
                        Label("Conto archiviato", systemImage: "archivebox")
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("Modifica conto…") { router.accountAction = .edit(accountID) }
                    if !balance.account.isArchived {
                        Button("Rimuovi conto…", role: .destructive) { router.accountAction = .remove(accountID) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func assetSummary(_ holding: AssetHolding) -> some View {
        let row = AssetTableRow(holding)
        return Form {
            Section {
                LabeledContent("Asset", value: row.name)
                LabeledContent("Quote", value: row.quantityText)
                LabeledContent("Prezzo medio", value: row.averageCostText)
                LabeledContent("Valore", value: row.valueText)
                LabeledContent("Profitto", value: row.gainText)
            }
            Section {
                Button("Apri l'asset") { open(.asset(holding.id)) }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Toolbar e azioni

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if showsAssetsTab {
            ToolbarItem(placement: .principal) {
                Picker("Vista", selection: $tab) {
                    Text("Movimenti").tag(Tab.movements)
                    Text("Asset").tag(Tab.assets)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
        if detail.showsTransferButton {
            ToolbarItem(placement: .primaryAction) {
                Button("Trasferisci…", systemImage: "arrow.left.arrow.right") {
                    router.newTransfer(from: accountID)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                NewItemMenu(account: accountID, showsAssetActions: detail.showsAssetActions)
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button("Inspector", systemImage: "sidebar.right") {
                isInspectorPresented.toggle()
            }
            .help(isInspectorPresented ? "Nascondi l'inspector" : "Mostra l'inspector")
        }
    }

    /// Una pagina sopra il conto, nello stesso stack: si torna con le frecce di cronologia (M5).
    private func open(_ route: AccountsRoute) {
        router.accountsPath.append(route)
    }

    private func deletePending() {
        guard let id = pendingDeletion else { return }
        pendingDeletion = nil
        deleteMovement(id, deleter: repositories.deleter, router: router) { deleteError = $0 }
        if selectedMovement == id { selectedMovement = nil }
    }
}

/// Una riga della tabella degli asset del conto (M5).
struct AssetTableRow: Identifiable {
    let holding: AssetHolding
    let name: String
    let quantity: Int64
    let value: Int64
    /// Profitto o perdita non realizzati; 0 senza prezzo.
    let gain: Int64
    let quantityText: String
    let averageCostText: String
    let valueText: String
    let gainText: String

    var id: AssetID { holding.id }

    init(_ holding: AssetHolding) {
        self.holding = holding
        let currency = holding.asset.currency
        name = "\(holding.asset.symbol) · \(holding.asset.name)"
        quantity = holding.position.quantity
        value = holding.value
        gain = holding.unrealized ?? 0
        quantityText = AssetUnitsFormat.quantity(holding.position.quantity)
        averageCostText = holding.position.averageCost.map { $0.formatted(.currency(code: currency)) } ?? "—"
        valueText = MoneyFormat.string(minorUnits: holding.value, currency: currency)
        if let unrealized = holding.unrealized {
            let amount = MoneyFormat.string(minorUnits: unrealized, currency: currency, signed: true)
            if let fraction = holding.unrealizedFraction {
                let percent = (fraction as NSDecimalNumber).doubleValue
                    .formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always()))
                gainText = "\(amount) · \(percent)"
            } else {
                gainText = amount
            }
        } else {
            gainText = "—"
        }
    }
}
#endif
