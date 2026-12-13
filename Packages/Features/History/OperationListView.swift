import Core
import DesignSystem
import SwiftUI

/// Elenco dello Storico: con selezione nella colonna di una split view, senza in uno stack.
typealias HistoryList<Content: View> = SelectableList<HistoryRoute, Content>

/// Riga che apre `route` nello Storico. Su Mac il dettaglio non ha uno stack: la route si aggiunge al percorso.
struct HistoryRouteRow<Content: View>: View {
    let route: HistoryRoute
    let isSelectable: Bool
    @ViewBuilder let content: Content
    @Environment(AppRouter.self) private var router

    var body: some View {
        RouteRow(route: route, isSelectable: isSelectable, open: { router.historyPath.append($0) }) {
            content
        }
    }
}

#if os(iOS)
/// Campo di ricerca sotto il picker dei segmenti, sempre in vista (MIGLIORIE-GRAFICHE G4).
struct HistorySearchField: View {
    @Binding var text: String
    let isFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Nota, categoria o conto", text: $text)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused(isFocused)
            if !text.isEmpty {
                Button("Cancella ricerca", systemImage: "xmark.circle.fill") {
                    text = ""
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        // Il fondo dei campi di sistema, non il vetro: la barra sopra l'elenco è già quella di sistema (G4).
        .background(.fill.tertiary, in: Capsule())
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

/// Barra di ricerca propria, per "Operazioni del mese": nell'elenco completo la ricerca sta nella stessa
/// barra del selettore dei segmenti, in `HistoryRoot`.
private struct OwnSearchBar: ViewModifier {
    let isEnabled: Bool
    @Binding var text: String
    let isFocused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        if isEnabled {
            content.safeAreaBar(edge: .top, spacing: 0) {
                HistorySearchField(text: $text, isFocused: isFocused)
            }
        } else {
            content
        }
    }
}
#endif

/// Segmento Operazioni e vista "Operazioni del mese" (§ 8.3): operazioni e trasferimenti.
struct OperationListView: View {
    let selection: Binding<HistoryRoute?>?
    @State private var model: OperationListModel
    @State private var pendingDeletion: MovementID?
    /// Testo cercato nella barra di `HistoryRoot` su iPhone e iPad; `nil` se la ricerca è di questa vista.
    let searchText: Binding<String>?
    @FocusState private var isSearchFocused: Bool
    /// "Scegli mese…" o "Scegli anno…" del filtro Periodo (G4).
    @State private var periodChooser: PeriodChooser.Kind?
    @Environment(AppRouter.self) private var router

    init(
        month: YearMonth?,
        repositories: HistoryRepositories,
        selection: Binding<HistoryRoute?>? = nil,
        searchText: Binding<String>? = nil
    ) {
        self.selection = selection
        self.searchText = searchText
        _model = State(initialValue: OperationListModel(month: month, repositories: repositories))
    }

    /// I movimenti di una categoria in un mese o in un anno, da una riga delle Statistiche (S3).
    init(category: CategoryID, period: StatisticsPeriod, repositories: HistoryRepositories) {
        selection = nil
        searchText = nil
        _model = State(initialValue: OperationListModel(period: period, category: category, repositories: repositories))
    }

    /// Gli acquisti o le vendite di asset di un mese o di un anno, da "Acquisti di asset" o "Vendite di asset" nelle
    /// Statistiche (§ 8.10).
    init(assetTrades kind: AssetTradeKind, period: StatisticsPeriod, repositories: HistoryRepositories) {
        selection = nil
        searchText = nil
        _model = State(initialValue: OperationListModel(
            period: period, category: nil, assetTradeKind: kind, repositories: repositories
        ))
    }

    var body: some View {
        @Bindable var model = model
        HistoryList(selection: selection) {
            if model.month != nil, !model.isCategoryView, let currency = model.currency {
                Section {
                    PeriodSummary(totals: model.totals, currency: currency)
                }
            }
            #if os(macOS)
            // Sul Mac i filtri a pillola, sempre in vista in cima all'elenco (MIGLIORIE-GRAFICHE G4).
            Section {
                filterPills
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            #endif
            ForEach(model.sections) { section in
                Section {
                    ForEach(section.items) { item in
                        row(item)
                    }
                } header: {
                    dayHeader(section.day)
                }
            }
            if model.hasMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .onAppear { model.loadMore() }
            }
        }
        .overlay { emptyState }
        .modifier(CategoryViewTitle(title: categoryViewTitle))
        #if os(iOS)
        // Titolo piccolo e fisso: con il titolo grande che si comprime e la ricerca propria sotto, un elenco lungo
        // quasi quanto lo schermo faceva alternare titolo grande e piccolo. `.inlineLarge` non basta qui: con il
        // pulsante indietro il titolo passa comunque da sotto i pulsanti alla loro riga.
        .modifier(InlineTitle(isEnabled: searchText == nil))
        #endif
        #if os(macOS)
        // I movimenti di una categoria si aprono nel dettaglio anche con il segmento Operazioni nella colonna
        // accanto, che ha già la sua ricerca: due `.searchable` nella stessa toolbar fanno chiudere l'app
        // ("already contains an item with the identifier com.apple.SwiftUI.search").
        .modifier(MacSearch(isEnabled: !model.isCategoryView, text: $model.searchText, isFocused: $isSearchFocused))
        #else
        // Non `.searchable`: starebbe sopra il picker dei segmenti e lo sposterebbe a ogni cambio di segmento.
        .modifier(OwnSearchBar(isEnabled: searchText == nil, text: $model.searchText, isFocused: $isSearchFocused))
        .onChange(of: searchText?.wrappedValue, initial: true) { _, text in
            if let text {
                model.searchText = text
            }
        }
        .scrollDismissesKeyboard(.interactively)
        #endif
        .onAppear(perform: focusSearchIfPending)
        .onChange(of: router.isSearchPending) { focusSearchIfPending() }
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                filterMenu
            }
        }
        #endif
        .sheet(item: $periodChooser) { kind in
            PeriodChooser(kind: kind, months: model.movementMonths, selection: model.period) { period in
                model.period = period
            }
        }
        .movementDeletionAlert(Binding(get: { model.deleteError }, set: { _ in model.clearDeleteFailure() }))
        #if os(macOS)
        .onDeleteCommand {
            switch selection?.wrappedValue {
            case .operation(let id): pendingDeletion = .operation(id)
            case .transfer(let id): pendingDeletion = .transfer(id)
            case .assetTrade(let id): pendingDeletion = .assetTrade(id)
            case .assetTransfer(let id): pendingDeletion = .assetTransfer(id)
            default: break
            }
        }
        #endif
        .task(id: model.query) { await model.observeItems() }
        .task { await model.observeTotals() }
        .task { await model.observeCategories() }
        .task { await model.observeAccounts() }
        .task(id: model.filter) { await model.observeDayTotals() }
        .task { await model.observeMovementMonths() }
    }

    /// "Oggi" e a destra entrate − uscite del giorno, con i filtri attivi (G4).
    private func dayHeader(_ day: Day) -> some View {
        HStack {
            Text(DayFormat.sectionTitle(day, today: today))
            Spacer()
            if let total = model.dayTotal(day), let currency = model.currency {
                let text = MoneyFormat.string(minorUnits: total, currency: currency, signed: true)
                Text(text)
                    .monospacedDigit()
                    .accessibilityLabel("Totale del giorno \(text)")
            }
        }
    }

    private var today: Day {
        Day(containing: Date())
    }

    /// Titolo e sottotitolo dei movimenti di una categoria (S3), o degli acquisti o delle vendite di asset, che seguono
    /// i filtri; `nil` nelle altre viste, che hanno il titolo da chi le mostra.
    private var categoryViewTitle: CategoryViewTitle.Title? {
        guard model.isCategoryView else { return nil }
        let subject: String? = switch model.assetTradeKind {
        case .buy: String(localized: "Acquisti di asset")
        case .sell: String(localized: "Vendite di asset")
        case .opening, nil: model.categories.first(where: { $0.id == model.categoryID })?.name
        }
        let period = model.period.map(Self.periodTitle)
        #if os(iOS)
        // "Spesa" con sotto "Dicembre 2026": unito in una riga il titolo veniva troncato.
        if let subject {
            return CategoryViewTitle.Title(title: subject, subtitle: period)
        }
        return CategoryViewTitle.Title(title: period ?? String(localized: "Movimenti"), subtitle: nil)
        #else
        // "Spesa · Dicembre 2026".
        let parts = [subject, period].compactMap(\.self)
        return CategoryViewTitle.Title(
            title: parts.isEmpty ? String(localized: "Movimenti") : parts.joined(separator: " · "),
            subtitle: nil
        )
        #endif
    }

    private static func periodTitle(_ period: StatisticsPeriod) -> String {
        switch period {
        case .month(let month): DayFormat.monthTitle(month)
        case .year(let year): String(year)
        }
    }

    /// Solo dall'elenco completo, non da "Operazioni del mese". Se la ricerca sta nella barra di
    /// `HistoryRoot`, il focus lo dà lei.
    private func focusSearchIfPending() {
        guard router.isSearchPending, model.period == nil, searchText == nil else { return }
        router.isSearchPending = false
        isSearchFocused = true
    }

    private func row(_ item: MovementListItem) -> some View {
        HistoryRouteRow(route: HistoryRoute(item.id), isSelectable: selection != nil) {
            MovementRow(item: item, today: today, account: model.accountID)
        }
        .movementActions(item.id, pendingDeletion: $pendingDeletion) { delete(item.id) }
    }

    private func delete(_ id: MovementID) {
        // Un dettaglio aperto su questo movimento non avrebbe più nulla da mostrare.
        let route = HistoryRoute(id)
        router.historyPath.removeAll { $0 == route }
        Task { await model.delete(id) }
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.loadFailed, model.items.isEmpty {
            ContentUnavailableView(
                "Dati non disponibili",
                systemImage: "exclamationmark.triangle",
                description: Text("Non è stato possibile caricare i movimenti.")
            )
        } else if model.hasLoaded, model.items.isEmpty {
            if model.isSearching {
                ContentUnavailableView.search(text: model.searchText)
            } else if model.isFiltering {
                ContentUnavailableView {
                    Label("Nessun risultato", systemImage: "line.3.horizontal.decrease.circle")
                } actions: {
                    Button("Togli i filtri") { model.clearFilters() }
                }
            } else {
                ContentUnavailableView {
                    Label("Nessun movimento", systemImage: "tray")
                } actions: {
                    Button("Nuova operazione") { router.newOperation() }
                }
            }
        }
    }

    // MARK: Filtri (G4)

    #if os(macOS)
    /// Tipo, Categoria, Conto e Periodo. Quelli che non servono non compaiono: la categoria con trasferimenti e
    /// investimenti, il conto con un conto solo, il periodo dove lo decide la vista.
    private var filterPills: some View {
        @Bindable var model = model
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Con i soli acquisti o le sole vendite di asset Tipo e Categoria escluderebbero tutto.
                if model.showsKindAndCategoryFilters {
                    MenuPill(String(localized: "Tipo"), value: model.kind.map(Self.kindTitle), onClear: { model.kind = nil }) {
                        Picker("Tipo", selection: $model.kind) {
                            Text("Tutti").tag(MovementKind?.none)
                            ForEach([MovementKind.income, .expense, .transfer, .investment], id: \.self) { kind in
                                Text(Self.kindTitle(kind)).tag(MovementKind?.some(kind))
                            }
                        }
                        .pickerStyle(.inline)
                    }
                }
                if model.showsKindAndCategoryFilters, !model.visibleCategories.isEmpty || model.categoryID != nil {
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
                    MenuPill(String(localized: "Conto"), value: model.filteredAccount?.name, onClear: { model.accountID = nil }) {
                        Picker("Conto", selection: $model.accountID) {
                            Text("Tutti").tag(AccountID?.none)
                            ForEach(model.accounts) { account in
                                AccountLabel(account).tag(AccountID?.some(account.id))
                            }
                        }
                        .pickerStyle(.inline)
                    }
                }
                if model.showsPeriodFilter {
                    MenuPill(String(localized: "Periodo"), value: model.period.map(Self.periodTitle), onClear: { model.period = nil }) {
                        periodMenu
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .scrollClipDisabled()
    }
    #endif

    #if os(iOS)
    /// Il menu Filtri di iPhone e iPad: una riga per filtro, con l'icona e sotto il valore scelto; ogni riga apre
    /// le sue scelte. Il menu resta corto con qualunque numero di categorie, e si vede subito cosa è filtrato.
    private var filterMenu: some View {
        @Bindable var model = model
        return Menu {
            // Con i soli acquisti o le sole vendite di asset Tipo e Categoria escluderebbero tutto.
            if model.showsKindAndCategoryFilters {
                Picker(selection: $model.kind) {
                    Text("Tutte").tag(MovementKind?.none)
                    Label("Entrate", systemImage: "arrow.down.circle").tag(MovementKind?.some(.income))
                    Label("Uscite", systemImage: "arrow.up.circle").tag(MovementKind?.some(.expense))
                    Label("Trasferimenti", systemImage: "arrow.left.arrow.right").tag(MovementKind?.some(.transfer))
                    Label("Investimenti", systemImage: "chart.line.uptrend.xyaxis").tag(MovementKind?.some(.investment))
                } label: {
                    Label("Tipo", systemImage: "arrow.up.arrow.down")
                }
                .pickerStyle(.menu)
            }
            // Trasferimenti e investimenti non hanno categoria (§ 8.3).
            if model.showsKindAndCategoryFilters, model.kind != .transfer, model.kind != .investment {
                Picker(selection: $model.categoryID) {
                    Text("Tutte").tag(CategoryID?.none)
                    ForEach(model.visibleCategories) { category in
                        Label(category.name, systemImage: category.symbol).tag(CategoryID?.some(category.id))
                    }
                } label: {
                    Label("Categoria", systemImage: "tag")
                }
                .pickerStyle(.menu)
            }
            if model.showsAccountFilter {
                Picker(selection: $model.accountID) {
                    Text("Tutti").tag(AccountID?.none)
                    ForEach(model.accounts) { account in
                        AccountLabel(account).tag(AccountID?.some(account.id))
                    }
                } label: {
                    Label("Conto", systemImage: "building.columns")
                }
                .pickerStyle(.menu)
            }
            if model.showsPeriodFilter {
                Menu {
                    periodMenu
                } label: {
                    Label("Periodo", systemImage: "calendar")
                    Text(model.period.map(Self.periodTitle) ?? String(localized: "Tutti"))
                }
            }
            if model.isFiltering {
                Divider()
                Button("Togli i filtri", systemImage: "xmark.circle") { model.clearFilters() }
            }
        } label: {
            // Icona e numero dei filtri attivi uno accanto all'altro, come vista propria: nella toolbar di un
            // `Label` resta solo il simbolo, e un numero disegnato sopra non si vedeva.
            HStack(spacing: 4) {
                Image(systemName: model.isFiltering
                    ? "line.3.horizontal.decrease.circle.fill"
                    : "line.3.horizontal.decrease.circle")
                if model.activeFilterCount > 0 {
                    Text(model.activeFilterCount, format: .number)
                        .font(.subheadline.bold())
                        .monospacedDigit()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Filtri")
        }
        .accessibilityValue(
            model.activeFilterCount == 0
                ? String(localized: "Nessun filtro")
                : String(localized: "\(model.activeFilterCount) attivi")
        )
    }
    #endif

    /// Tutti, gli ultimi mesi, poi un mese o un anno qualsiasi tra quelli con movimenti.
    @ViewBuilder
    private var periodMenu: some View {
        Button("Tutti") { model.period = nil }
        Section {
            ForEach(model.periodShortcuts, id: \.self) { month in
                Button(DayFormat.monthTitle(month)) { model.period = .month(month) }
            }
        }
        Section {
            Button("Scegli mese…") { periodChooser = .month }
            Button("Scegli anno…") { periodChooser = .year }
        }
    }

    private static func kindTitle(_ kind: MovementKind) -> String {
        switch kind {
        case .income: String(localized: "Entrate")
        case .expense: String(localized: "Uscite")
        case .transfer: String(localized: "Trasferimenti")
        case .investment: String(localized: "Investimenti")
        }
    }
}

/// "Scegli mese…" e "Scegli anno…" del filtro Periodo (G4): i mesi, o gli anni, che hanno movimenti, dal più recente.
private struct PeriodChooser: View {
    enum Kind: String, Identifiable {
        case month
        case year

        var id: Self { self }
    }

    let kind: Kind
    let months: [YearMonth]
    let selection: StatisticsPeriod?
    let onPick: (StatisticsPeriod) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                switch kind {
                case .month:
                    ForEach(years, id: \.self) { year in
                        Section(String(year)) {
                            ForEach(months.filter { $0.year == year }, id: \.self) { month in
                                choice(DayFormat.monthTitle(month), period: .month(month))
                            }
                        }
                    }
                case .year:
                    ForEach(years, id: \.self) { year in
                        choice(String(year), period: .year(year))
                    }
                }
            }
            .overlay {
                if months.isEmpty {
                    ContentUnavailableView("Nessun movimento", systemImage: "tray")
                }
            }
            .navigationTitle(kind == .month ? "Scegli mese" : "Scegli anno")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 400)
        #endif
    }

    private var years: [Int] {
        Array(Set(months.map(\.year))).sorted(by: >)
    }

    private func choice(_ title: String, period: StatisticsPeriod) -> some View {
        Button {
            onPick(period)
            dismiss()
        } label: {
            HStack {
                Text(title)
                    .foregroundStyle(Color.primary)
                Spacer()
                if selection == period {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == period ? .isSelected : [])
    }
}

/// Titolo della vista solo quando è lei a deciderlo (S3): altrimenti resta quello di chi la mostra.
private struct CategoryViewTitle: ViewModifier {
    struct Title {
        let title: String
        let subtitle: String?
    }

    let title: Title?

    func body(content: Content) -> some View {
        if let title {
            if let subtitle = title.subtitle {
                content
                    .navigationTitle(title.title)
                    .navigationSubtitle(subtitle)
            } else {
                content.navigationTitle(title.title)
            }
        } else {
            content
        }
    }
}

#if os(iOS)
/// Il titolo delle viste con la ricerca propria ("Operazioni del mese", movimenti di una categoria): piccolo, nella
/// barra, con il periodo nel sottotitolo. Nell'elenco completo lo decide `HistoryRoot`.
private struct InlineTitle: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.toolbarTitleDisplayMode(.inline)
        } else {
            content
        }
    }
}
#endif

#if os(macOS)
/// La ricerca nella toolbar della finestra, solo dove non c'è già: una finestra del Mac ne accetta una.
private struct MacSearch: ViewModifier {
    let isEnabled: Bool
    @Binding var text: String
    let isFocused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .searchable(text: $text, prompt: "Nota, categoria o conto")
                .searchFocused(isFocused)
        } else {
            content
        }
    }
}
#endif
