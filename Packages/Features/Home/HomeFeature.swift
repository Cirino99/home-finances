import Core
import DesignSystem
import OperationEditorFeature
import SwiftUI

/// Home (§ 8.2): riepilogo del mese e ultime operazioni. L'aggiunta sta nell'accessorio della tab bar o nella toolbar (G1).
public struct HomeView: View {
    private let operations: any OperationRepository
    private let transfers: any TransferRepository
    private let assets: any AssetRepository
    @State private var model: HomeModel
    #if os(macOS)
    /// Il riquadro Patrimonio, solo nel Riepilogo del Mac, che non ha una pagina Conti (MIGLIORIE-GRAFICHE C2).
    @State private var netWorth: NetWorthModel
    private static let netWorthMonthCount = 12
    private static let netWorthID = "netWorth"
    #endif
    @State private var pendingDeletion: MovementID?
    @State private var deleteError: String?
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// "Includi investimenti" delle Statistiche (S4): il confronto nel riepilogo lo segue.
    @AppStorage("statisticsIncludesInvestments") private var includesInvestments = false
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// iPad in orizzontale mostra più categorie (G2): lo dice la forma dell'elenco.
    @State private var isLandscape = false
    #endif

    public init(
        operations: any OperationRepository,
        transfers: any TransferRepository,
        movements: any MovementRepository,
        accounts: any AccountRepository,
        assets: any AssetRepository
    ) {
        self.operations = operations
        self.transfers = transfers
        self.assets = assets
        _model = State(initialValue: HomeModel(operations: operations, movements: movements, accounts: accounts))
        #if os(macOS)
        _netWorth = State(initialValue: NetWorthModel(monthCount: Self.netWorthMonthCount, movements: movements))
        #endif
    }

    public var body: some View {
        #if os(macOS)
        ScrollViewReader { proxy in
            content
                .onChange(of: router.isNetWorthPending, initial: true) { scrollToNetWorthIfPending(proxy) }
                .onChange(of: netWorth.currency) { scrollToNetWorthIfPending(proxy) }
                .task { await netWorth.observeBalances() }
                .task { await netWorth.observeHistory() }
        }
        #else
        content
        #endif
    }

    #if os(macOS)
    /// Dal patrimonio in fondo alla sidebar: si scorre quando il riquadro c'è.
    private func scrollToNetWorthIfPending(_ proxy: ScrollViewProxy) {
        guard router.isNetWorthPending, netWorth.currency != nil else { return }
        router.isNetWorthPending = false
        withAnimation {
            proxy.scrollTo(Self.netWorthID, anchor: .top)
        }
    }

    @ViewBuilder
    private var netWorthSection: some View {
        if let currency = netWorth.currency {
            Section {
                NetWorthCard(
                    title: netWorth.hasAssets ? String(localized: "Patrimonio") : String(localized: "Saldo totale"),
                    amount: netWorth.total,
                    trend: netWorth.trend,
                    monthCount: Self.netWorthMonthCount,
                    currency: currency,
                    figures: netWorth.hasAssets
                        ? [
                            NetWorthCard.Figure(String(localized: "Liquidità"), amount: netWorth.liquidity),
                            NetWorthCard.Figure(String(localized: "Investimenti"), amount: netWorth.investments),
                        ]
                        : [],
                    style: .full
                )
                // Sulla riga e non sulla sezione: `scrollTo` trova le righe dell'elenco.
                .id(Self.netWorthID)
            }
        }
    }
    #endif

    private var content: some View {
        List {
            if let currency = model.currency {
                Section {
                    MonthSummary(
                        month: model.month,
                        totals: model.totals,
                        change: model.spendingChange,
                        comparison: model.comparison,
                        averageSpending: model.averageSpending,
                        currency: currency
                    )
                }
                categorySection(currency: currency)
            }
            recentSection
            #if os(macOS)
            netWorthSection
            #endif
        }
        // Non `.inset` su Mac: le righe della Home, che arrivano dopo il primo disegno, restavano schiacciate.
        .splitListStyle()
        #if os(iOS)
        .listSectionSpacing(.compact)
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isLandscape = $0 }
        #endif
        .navigationTitle("Home")
        .toolbar {
            // Il mese nella barra, al posto della riga con le frecce dentro l'elenco (G2).
            ToolbarItem(placement: .primaryAction) {
                monthMenu
            }
        }
        #if os(iOS)
        // Come lo Storico: titolo grande ma fisso nella barra, uguale in tutte le sezioni (§ 9).
        .toolbarTitleDisplayMode(.inlineLarge)
        #endif
        .navigationDestination(for: HomeRoute.self) { route in
            switch route {
            case .operation(let id):
                OperationDetailView(id: id, operations: operations)
            case .transfer(let id):
                TransferDetailView(id: id, transfers: transfers)
            case .assetTrade(let id):
                AssetTradeDetailView(id: id, assets: assets)
            case .assetTransfer(let id):
                AssetTransferDetailView(id: id, assets: assets)
            }
        }
        .movementDeletionAlert($deleteError)
        .task(id: model.month) { await model.observeTotals() }
        .task(id: model.categoryRange) { await model.observeCategoryTotals() }
        .task(id: model.comparison) { await model.observeComparisonTotals() }
        .task { await model.observeFirstMovement() }
        .onChange(of: includesInvestments, initial: true) {
            model.includesInvestments = includesInvestments
        }
        .task { await model.observeRecent() }
        .task { await model.observeCurrency() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.refreshToday()
            }
        }
    }

    /// Come nello Storico (PIANO-GRAFICA § 2.5). Un dettaglio aperto su questo movimento non avrebbe più nulla da mostrare.
    private func delete(_ id: MovementID) {
        let route = HomeRoute(id)
        router.homePath.removeAll { $0 == route }
        let deleter = MovementDeleter(operations: operations, transfers: transfers, assets: assets)
        Task {
            do {
                try await deleter.delete(id)
            } catch {
                deleteError = MovementDeleter.failureMessage(for: error, of: id)
            }
        }
    }

    /// Il mese in un pulsante con menu (G2): precedente, successivo, corrente e gli ultimi mesi.
    private var monthMenu: some View {
        Menu {
            Section {
                Button("Mese corrente", systemImage: "calendar", action: model.goToCurrentMonth)
                    .disabled(model.isCurrentMonth)
                Button("Mese precedente", systemImage: "chevron.left", action: model.goToPreviousMonth)
                    .disabled(!model.canGoToPreviousMonth)
                Button("Mese successivo", systemImage: "chevron.right", action: model.goToNextMonth)
                    .disabled(!model.canGoToNextMonth)
            }
            Picker("Scegli il mese", selection: Binding(get: { model.month }, set: { model.select($0) })) {
                ForEach(model.recentMonths, id: \.self) { month in
                    Text(DayFormat.monthTitle(month)).tag(month)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                Text(DayFormat.monthTitle(model.month))
                // Su Mac il menu disegna già la sua freccia.
                #if os(iOS)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
                #endif
            }
        }
        .accessibilityLabel("Mese")
        .accessibilityValue(DayFormat.monthTitle(model.month))
    }

    /// Righe al massimo di "Spese per categoria" (G2): 4 su iPhone, 3 con le dimensioni di testo per
    /// l'accessibilità, 8 su iPad in orizzontale e su Mac.
    private var categoryRowLimit: Int {
        #if os(macOS)
        return 8
        #else
        if dynamicTypeSize.isAccessibilitySize { return 3 }
        return horizontalSizeClass == .regular && isLandscape ? 8 : 4
        #endif
    }

    /// Le categorie di spesa del mese, dalla più alta, con una barra relativa alla più alta; oltre il limite,
    /// "Altre N categorie" in fondo (G2). "Tutte" e "Altre" aprono le Statistiche, una categoria i suoi movimenti.
    @ViewBuilder
    private func categorySection(currency: String) -> some View {
        let rows = model.categoryRows(limit: categoryRowLimit)
        if !model.hasLoadedCategories {
            // Niente "Nessuna spesa" per un istante, prima che i dati arrivino.
            EmptyView()
        } else if rows.shown.isEmpty {
            Section("Spese per categoria") {
                Text("Nessuna spesa a \(DayFormat.periodName(.month(model.month)))")
                    .foregroundStyle(.secondary)
            }
        } else {
            Section {
                ForEach(rows.shown) { row in
                    Button {
                        if let category = row.category {
                            router.showCategory(category.id, in: .month(model.month))
                        }
                    } label: {
                        CategorySpendingRow(
                            title: row.name,
                            amount: row.amount,
                            barLength: barLength(row.amount),
                            spokenShare: share(row.amount),
                            change: model.change(of: row),
                            comparison: model.comparison,
                            color: row.color,
                            currency: currency
                        ) {
                            if let category = row.category {
                                CategoryIcon(symbol: category.symbol, color: category.color)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Mostra i movimenti")
                }
                if let others = rows.others {
                    Button {
                        router.showStatistics(.month(model.month))
                    } label: {
                        CategorySpendingRow(
                            title: String(localized: "Altre \(others.count) categorie"),
                            amount: others.amount,
                            barLength: barLength(others.amount),
                            spokenShare: nil,
                            change: nil,
                            comparison: nil,
                            color: .gray,
                            currency: currency
                        ) {
                            CircleIcon(symbol: "ellipsis", color: .gray)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Mostra le Statistiche del mese")
                }
            } header: {
                HStack {
                    Text("Spese per categoria")
                    Spacer()
                    Button("Tutte") { router.showStatistics(.month(model.month)) }
                        .font(.subheadline)
                        .textCase(nil)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
        }
    }

    /// Relativa alla categoria più alta del mese; "Altre" può superarla, e allora la barra è piena.
    private func barLength(_ amount: Int64) -> Double {
        let largest = model.largestCategoryAmount
        return largest > 0 ? min(Double(amount) / Double(largest), 1) : 0
    }

    /// Quota sulle spese del mese, letta da VoiceOver.
    private func share(_ amount: Int64) -> Double {
        model.spending > 0 ? Double(amount) / Double(model.spending) : 0
    }

    @ViewBuilder
    private var recentSection: some View {
        if model.hasLoadedRecent {
            if model.recent.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("Nessun movimento", systemImage: "tray")
                    } actions: {
                        Button("Nuova operazione") { router.newOperation() }
                    }
                }
            } else {
                Section("Ultimi movimenti") {
                    ForEach(model.recent) { item in
                        NavigationLink(value: HomeRoute(item.id)) {
                            MovementRow(item: item, today: model.today)
                        }
                        .movementActions(item.id, pendingDeletion: $pendingDeletion) { delete(item.id) }
                    }
                    Button {
                        router.showAllOperations()
                    } label: {
                        Text("Vedi tutti")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                }
            }
        } else if model.loadFailed {
            Section {
                Text("Non è stato possibile caricare i dati.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Il riepilogo del mese (G2): il saldo in evidenza, una barra con la parte delle entrate andata in uscite,
/// entrate e uscite, e il confronto delle spese con la media degli ultimi 3 mesi (`docs/CONFRONTO-MEDIA.md`).
private struct MonthSummary: View {
    let month: YearMonth
    let totals: PeriodTotals
    let change: PercentChange?
    let comparison: PeriodComparison?
    let averageSpending: Int64?
    let currency: String
    @ScaledMetric(relativeTo: .body) private var barHeight: CGFloat = 10
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Saldo di \(DayFormat.periodName(.month(month)))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(MoneyFormat.string(minorUnits: totals.balance, currency: currency, signed: true))
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                    .foregroundStyle(totals.balance < 0 ? Color.expense : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            bar
            // Affiancate; una sotto l'altra con le dimensioni di testo per l'accessibilità. Non `ViewThatFits`:
            // nelle righe di un elenco del Mac prova più misure e la riga può restare schiacciata.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    amount("Entrate", totals.income, color: .income, alignment: .leading)
                    amount("Uscite", totals.expense, color: .expense, alignment: .leading)
                }
            } else {
                HStack(alignment: .top) {
                    amount("Entrate", totals.income, color: .income, alignment: .leading)
                    Spacer()
                    amount("Uscite", totals.expense, color: .expense, alignment: .trailing)
                }
            }
            // Senza storico prima del mese il confronto non si mostra.
            if let change, let comparison, let averageSpending {
                ComparisonLine(
                    change: change,
                    comparison: comparison,
                    kind: .expense,
                    average: MoneyFormat.string(minorUnits: averageSpending, currency: currency)
                )
            }
        }
        .padding(.vertical, 4)
    }

    /// Uscite sulle entrate: rossa la parte spesa, verde quella che resta. Tutta rossa se si è speso di più.
    private var bar: some View {
        ProportionBar(
            [
                ProportionBar.Segment(fraction: spentShare, color: .expense),
                ProportionBar.Segment(fraction: totals.income > 0 ? 1 - spentShare : 0, color: .income),
            ],
            height: barHeight
        )
    }

    private var spentShare: Double {
        guard totals.income > 0 else { return totals.expense > 0 ? 1 : 0 }
        return min(Double(totals.expense) / Double(totals.income), 1)
    }

    private func amount(_ title: LocalizedStringKey, _ value: Int64, color: Color, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(MoneyFormat.string(minorUnits: value, currency: currency))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Una categoria di spesa in Home (G2): icona, nome, importo e una barra relativa alla categoria più alta.
/// Per VoiceOver è un elemento solo: "Casa, 650 euro, 49 per cento delle spese".
private struct CategorySpendingRow<Icon: View>: View {
    let title: String
    let amount: Int64
    let barLength: Double
    /// Quota sulle spese del mese; `nil` per "Altre N categorie", che si legge solo con l'importo.
    let spokenShare: Double?
    /// Variazione sulla media, solo a mese concluso: con il mese in corso resta nel riepilogo.
    let change: PercentChange?
    let comparison: PeriodComparison?
    let color: Color
    let currency: String
    @ViewBuilder let icon: Icon
    @ScaledMetric(relativeTo: .body) private var barHeight: CGFloat = 4

    var body: some View {
        HStack(spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .lineLimit(1)
                    Spacer()
                    Text(MoneyFormat.string(minorUnits: amount, currency: currency))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                HStack(spacing: 8) {
                    ProportionBar([ProportionBar.Segment(fraction: barLength, color: color)], height: barHeight)
                    // A destra della barra, testo breve: "↑ 12%", "= media", "nuova".
                    if let change, let comparison {
                        Text(ComparisonText.badge(change, comparison: comparison))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(ComparisonText.color(change, kind: .expense))
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(spokenValue)
    }

    private var spokenValue: String {
        let money = MoneyFormat.string(minorUnits: amount, currency: currency)
        guard let spokenShare else { return money }
        let percent = spokenShare.formatted(.percent.precision(.fractionLength(0)))
        var text = String(localized: "\(money), \(percent) delle spese")
        if let change, let comparison {
            text += ", " + ComparisonText.spoken(change, comparison: comparison)
        }
        return text
    }
}
