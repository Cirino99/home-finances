#if os(macOS)
import Core
import DesignSystem
import OperationEditorFeature
import SwiftUI

/// I movimenti del Mac (MIGLIORIE-GRAFICHE M2): sopra i totali del mese, o dei risultati della ricerca, e i filtri
/// per tipo; poi una tabella con colonne ordinabili e ridimensionabili; a destra l'inspector con il movimento scelto.
/// Doppio clic modifica, ⌫ elimina, il menu contestuale ha le stesse azioni; con più righe si possono eliminare
/// o esportare in CSV insieme.
struct MacMovementsView: View {
    @State private var model: MovementTableModel
    @State private var selection = Set<MovementID>()
    @State private var sortOrder = [KeyPathComparator(\MovementTableRow.date, order: .reverse)]
    @State private var pendingDeletion: Set<MovementID>?
    @State private var deleteError: String?
    @FocusState private var isSearchFocused: Bool
    /// Aperto la prima volta, poi come lo si lascia, anche tra i riavvii (M1).
    @AppStorage("macInspectorIsPresented") private var isInspectorPresented = true
    @Environment(AppRouter.self) private var router
    private let repositories: HistoryRepositories

    init(repositories: HistoryRepositories) {
        self.repositories = repositories
        _model = State(initialValue: MovementTableModel(repositories: repositories))
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            header
            Divider()
            table
        }
        .overlay { emptyState }
        .navigationTitle("Movimenti")
        .navigationSubtitle(model.showsAllPeriods ? String(localized: "Tutti i periodi") : DayFormat.monthTitle(model.month))
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Cerca")
        .searchScopes($model.scope, activation: .onSearchPresentation) {
            Text("Tutti i periodi").tag(MovementTableModel.SearchScope.allPeriods)
            Text("Solo \(DayFormat.monthTitle(model.month))").tag(MovementTableModel.SearchScope.month)
        }
        .searchFocused($isSearchFocused)
        .toolbar { toolbarContent }
        .inspector(isPresented: $isInspectorPresented) {
            inspector
                .inspectorColumnWidth(min: 260, ideal: 300, max: 400)
        }
        .confirmationDialog(
            deletionPrompt,
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible
        ) {
            Button("Elimina", role: .destructive) { deletePending() }
        }
        .movementDeletionAlert($deleteError)
        .onAppear(perform: focusSearchIfPending)
        .onChange(of: router.isSearchPending) { focusSearchIfPending() }
        // Un mese aperto dalla vista Anno delle Statistiche (M6): quel mese, senza la ricerca di prima.
        .onChange(of: router.pendingMovementsMonth, initial: true) {
            guard let month = router.pendingMovementsMonth else { return }
            router.pendingMovementsMonth = nil
            model.searchText = ""
            model.select(month)
        }
        // Le righe che non ci sono più non restano selezionate.
        .onChange(of: model.items) { _, items in
            let ids = Set(items.map(\.id))
            selection.formIntersection(ids)
        }
        .task(id: model.query) { await model.observeItems() }
        .task(id: model.query) { await model.observeSearchTotals() }
        .task(id: model.month) { await model.observeMonthTotals() }
        .task { await model.observeCurrency() }
        .task { await model.observeCategories() }
    }

    // MARK: Intestazione

    /// Totali e filtri su una riga se c'è spazio; altrimenti i filtri vanno sotto i totali, invece di schiacciarli.
    /// `ViewThatFits` qui va bene: l'intestazione non è una riga di un elenco (vedi `StatisticsView.controls`).
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 28) {
                totals
                Spacer(minLength: 16)
                filters
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 28) {
                    totals
                    Spacer(minLength: 0)
                }
                // Anche sotto può non bastare, per esempio con la finestra molto stretta: allora scorre.
                ScrollView(.horizontal, showsIndicators: false) {
                    filters
                }
                .scrollClipDisabled()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// Entrate, uscite e saldo del mese; durante la ricerca il numero dei risultati, con le loro entrate e uscite.
    @ViewBuilder
    private var totals: some View {
        if let totals = model.searchTotals, model.isSearching {
            VStack(alignment: .leading, spacing: 2) {
                Text("Risultati")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(totals.count, format: .number)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            amount("Entrate", value: totals.income, color: .income)
            amount("Uscite", value: totals.expense, color: .expense)
        } else {
            amount("Entrate", value: model.monthTotals.income, color: .income)
            amount("Uscite", value: model.monthTotals.expense, color: .expense)
            amount("Saldo", value: model.monthTotals.balance, color: model.monthTotals.balance < 0 ? .expense : .primary, signed: true)
        }
    }

    private var filters: some View {
        HStack(spacing: 8) {
            FilterPills(
                [
                    (MovementTableModel.Filter.all, "Tutti"),
                    (.income, "Entrate"),
                    (.expense, "Uscite"),
                    (.transfers, "Trasferimenti"),
                ],
                selection: Bindable(model).filter
            )
            .fixedSize()
            categoryAndAccountPills
        }
        .fixedSize()
    }

    /// Categoria e Conto come nello Storico di iPhone e iPad (G4); il periodo è quello della toolbar.
    @ViewBuilder
    private var categoryAndAccountPills: some View {
        @Bindable var model = model
        if !model.visibleCategories.isEmpty || model.categoryID != nil {
            MenuPill(
                String(localized: "Categoria"),
                value: model.categories.first { $0.id == model.categoryID }?.name,
                onClear: { model.categoryID = nil }
            ) {
                Picker("Categoria", selection: $model.categoryID) {
                    Text("Tutte").tag(CategoryID?.none)
                    ForEach(model.visibleCategories) { category in
                        Label(category.name, systemImage: category.symbol).tag(CategoryID?.some(category.id))
                    }
                }
                .pickerStyle(.inline)
            }
        }
        if model.showsAccountFilter {
            MenuPill(
                String(localized: "Conto"),
                value: model.accounts.first { $0.id == model.accountID }?.name,
                onClear: { model.accountID = nil }
            ) {
                Picker("Conto", selection: $model.accountID) {
                    Text("Tutti").tag(AccountID?.none)
                    ForEach(model.accounts) { account in
                        AccountLabel(account).tag(AccountID?.some(account.id))
                    }
                }
                .pickerStyle(.inline)
            }
        }
    }

    private func amount(_ title: LocalizedStringKey, value: Int64, color: Color, signed: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let currency {
                Text(MoneyFormat.string(minorUnits: value, currency: currency, signed: signed))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// La valuta dell'app (§ 6.1).
    private var currency: String? {
        model.currency
    }

    // MARK: Tabella

    private var rows: [MovementTableRow] {
        model.items.map { MovementTableRow($0) }.sorted(using: sortOrder)
    }

    private var table: some View {
        let rows = rows
        return Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Data", value: \.date) { row in
                Text(model.showsAllPeriods ? DayFormat.long(row.date) : DayFormat.relative(row.date, today: model.today))
                    .monospacedDigit()
                    // L'ultima riga chiede la pagina dopo, come nello Storico.
                    .onAppear {
                        if row.id == rows.last?.id { model.loadMore() }
                    }
            }
            .width(min: 70, ideal: model.showsAllPeriods ? 130 : 80)
            TableColumn("Descrizione", value: \.description) { row in
                Text(row.description)
                    .lineLimit(1)
            }
            .width(min: 120, ideal: 240)
            TableColumn("Categoria", value: \.category) { row in
                Text(row.category)
                    .foregroundStyle(row.isOperation ? Color.primary : Color.secondary)
                    .lineLimit(1)
            }
            .width(min: 80, ideal: 130)
            TableColumn("Conto", value: \.account) { row in
                Text(row.account)
                    .lineLimit(1)
            }
            .width(min: 80, ideal: 140)
            TableColumn("Importo", value: \.amount) { row in
                Text(row.amountText)
                    .monospacedDigit()
                    .foregroundStyle(row.amountColor)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 90, ideal: 110)
        }
        .contextMenu(forSelectionType: MovementID.self) { ids in
            contextMenu(for: ids)
        } primaryAction: { ids in
            // Doppio clic: modifica in un foglio.
            if ids.count == 1, let id = ids.first {
                router.editor = EditorRequest(editing: id)
            }
        }
        .onDeleteCommand {
            if !selection.isEmpty { pendingDeletion = selection }
        }
    }

    @ViewBuilder
    private func contextMenu(for ids: Set<MovementID>) -> some View {
        if ids.count == 1, let id = ids.first {
            Button("Modifica…") { router.editor = EditorRequest(editing: id) }
        }
        if !ids.isEmpty {
            Button("Esporta in CSV…") { export(ids) }
            Divider()
            Button(ids.count == 1 ? "Elimina…" : "Elimina \(ids.count) movimenti…", role: .destructive) {
                pendingDeletion = ids
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.hasLoaded, model.items.isEmpty {
            if model.isSearching {
                ContentUnavailableView.search(text: model.searchText)
            } else {
                ContentUnavailableView("Nessun movimento", systemImage: "tray", description: Text(DayFormat.monthTitle(model.month)))
            }
        } else if model.loadFailed, model.items.isEmpty {
            ContentUnavailableView(
                "Dati non disponibili",
                systemImage: "exclamationmark.triangle",
                description: Text("Non è stato possibile caricare i movimenti.")
            )
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button("Mese precedente", systemImage: "chevron.left", action: model.goToPreviousMonth)
                .disabled(!model.canGoToPreviousMonth || model.showsAllPeriods)
            monthMenu
            Button("Mese successivo", systemImage: "chevron.right", action: model.goToNextMonth)
                .disabled(!model.canGoToNextMonth || model.showsAllPeriods)
        }
        ToolbarItem(placement: .primaryAction) {
            Button("Inspector", systemImage: "sidebar.right") {
                isInspectorPresented.toggle()
            }
            .help(isInspectorPresented ? "Nascondi l'inspector" : "Mostra l'inspector")
        }
    }

    private var monthMenu: some View {
        Menu(DayFormat.monthTitle(model.month)) {
            Button("Mese corrente", action: model.goToCurrentMonth)
                .disabled(model.isCurrentMonth)
            Picker("Scegli il mese", selection: Binding(get: { model.month }, set: { model.select($0) })) {
                ForEach(model.recentMonths, id: \.self) { month in
                    Text(DayFormat.monthTitle(month)).tag(month)
                }
            }
            .pickerStyle(.inline)
        }
        .disabled(model.showsAllPeriods)
        .accessibilityLabel("Mese")
    }

    // MARK: Inspector

    @ViewBuilder
    private var inspector: some View {
        let selected = model.items.filter { selection.contains($0.id) }
        if selected.count == 1, let item = selected.first {
            detail(item.id)
                .environment(\.movementDetailStyle, .inspector)
                .id(item.id)
        } else if selected.count > 1 {
            selectionSummary(selected)
        } else {
            ContentUnavailableView("Nessuna selezione", systemImage: "cursorarrow.click")
        }
    }

    @ViewBuilder
    private func detail(_ id: MovementID) -> some View {
        let deselect = { selection.remove(id) }
        switch id {
        case .operation(let id):
            OperationDetailView(id: id, operations: repositories.operations) { _ = deselect() }
        case .transfer(let id):
            TransferDetailView(id: id, transfers: repositories.transfers) { _ = deselect() }
        case .assetTrade(let id):
            AssetTradeDetailView(id: id, assets: repositories.assets) { _ = deselect() }
        case .assetTransfer(let id):
            AssetTransferDetailView(id: id, assets: repositories.assets) { _ = deselect() }
        }
    }

    /// Più righe: quante, entrate e uscite, ed "Elimina N movimenti…".
    private func selectionSummary(_ items: [MovementListItem]) -> some View {
        let totals = MovementTotals(items)
        return Form {
            Section {
                LabeledContent("Movimenti", value: totals.count.formatted())
                if let currency {
                    LabeledContent("Entrate") {
                        Text(MoneyFormat.string(minorUnits: totals.income, currency: currency))
                            .monospacedDigit()
                            .foregroundStyle(Color.income)
                    }
                    LabeledContent("Uscite") {
                        Text(MoneyFormat.string(minorUnits: totals.expense, currency: currency))
                            .monospacedDigit()
                            .foregroundStyle(Color.expense)
                    }
                }
            } header: {
                Text("\(totals.count) movimenti selezionati")
            }
            Section {
                Button("Esporta in CSV…") { export(Set(items.map(\.id))) }
                Button("Elimina \(totals.count) movimenti…", role: .destructive) {
                    pendingDeletion = Set(items.map(\.id))
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Azioni

    private var deletionPrompt: String {
        let count = pendingDeletion?.count ?? 0
        return count == 1 ? String(localized: "Eliminare questo movimento?") : String(localized: "Eliminare \(count) movimenti?")
    }

    private func deletePending() {
        guard let ids = pendingDeletion else { return }
        pendingDeletion = nil
        let deleter = repositories.deleter
        Task {
            for id in ids {
                do {
                    try await deleter.delete(id)
                    selection.remove(id)
                } catch {
                    // Il primo errore si mostra e ferma il resto: per esempio una vendita successiva.
                    deleteError = MovementDeleter.failureMessage(for: error, of: id)
                    return
                }
            }
        }
    }

    /// Le righe nell'ordine della tabella, con le colonne dell'export completo (§ 10.5).
    private func export(_ ids: Set<MovementID>) {
        let movements = rows.map(\.item).filter { ids.contains($0.id) }
        router.dataTransferRequest = .exportMovements(movements)
    }

    /// ⌘F (§ 7.4): il router porta qui e chiede il campo di ricerca.
    private func focusSearchIfPending() {
        guard router.isSearchPending else { return }
        router.isSearchPending = false
        isSearchFocused = true
    }
}
#endif
