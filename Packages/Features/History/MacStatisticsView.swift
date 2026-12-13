#if os(macOS)
import Core
import DesignSystem
import SwiftUI

/// Le Statistiche come voce della sidebar del Mac (MIGLIORIE-GRAFICHE M1, M6): una categoria apre i suoi movimenti
/// nello stesso stack, e "Indietro" riporta alle Statistiche.
public struct MacStatisticsView: View {
    private let repositories: HistoryRepositories
    @Environment(AppRouter.self) private var router

    public init(
        operations: any OperationRepository,
        transfers: any TransferRepository,
        movements: any MovementRepository,
        categories: any CategoryRepository,
        accounts: any AccountRepository,
        assets: any AssetRepository
    ) {
        repositories = HistoryRepositories(
            operations: operations,
            transfers: transfers,
            movements: movements,
            categories: categories,
            accounts: accounts,
            assets: assets
        )
    }

    public var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.historyPath) {
            MacStatisticsContent(repositories: repositories)
                .navigationDestination(for: HistoryRoute.self) { route in
                    HistoryDestination(route: route, repositories: repositories)
                }
        }
    }
}

/// Riga della tabella delle categorie: i valori già pronti, anche quelli per ordinare le colonne.
struct StatisticsCategoryRow: Identifiable {
    let total: CategoryTotal
    let share: Double
    /// La media dei periodi di riferimento; `nil` senza confronto.
    let average: Int64?
    /// Il periodo precedente intero; `nil` finché non arriva.
    let previous: Int64?
    let change: PercentChange?

    var id: String { total.id }
    var name: String { total.name }
    var count: Int { total.count }
    var amount: Int64 { total.amount }
    var averageSortKey: Int64 { average ?? -1 }
    var previousSortKey: Int64 { previous ?? -1 }

    /// "nuova" sopra ogni aumento, le righe senza confronto in fondo.
    var changeSortKey: Int {
        switch change {
        case .new: .max
        case .percent(let value): value
        case nil: .min
        }
    }
}

/// Riga delle tabelle dei mesi e degli anni (vista Anno, M6).
struct StatisticsPeriodRow: Identifiable {
    let period: StatisticsPeriod
    let title: String
    /// Per ordinare dal più vecchio al più recente.
    let order: Int
    let income: Int64
    let expense: Int64

    var id: StatisticsPeriod { period }
    var balance: Int64 { income - expense }

    init(_ month: MonthTotals) {
        period = .month(month.month)
        title = DayFormat.monthTitle(month.month)
        order = month.month.year * 12 + month.month.month
        income = month.totals.income
        expense = month.totals.expense
    }

    init(_ year: YearTotals) {
        period = .year(year.year)
        title = String(year.year)
        order = year.year
        income = year.totals.income
        expense = year.totals.expense
    }
}

/// Le Statistiche del Mac (M6): nella toolbar periodo, tipo ed export; sotto il riepilogo con la variazione sulla
/// media in percentuale e in euro; due riquadri con le categorie in barre e l'andamento di 12 mesi; in fondo la tabella
/// delle categorie, e nella vista Anno anche quelle dei mesi e degli anni.
private struct MacStatisticsContent: View {
    /// La tabella in fondo: nella vista Mese solo le categorie.
    enum BottomTable: Hashable {
        case categories
        case months
        case years
    }

    @State private var model: StatisticsModel
    @State private var bottomTable = BottomTable.categories
    @State private var categorySelection: CategoryTotal.ID?
    @State private var categorySortOrder = [KeyPathComparator(\StatisticsCategoryRow.amount, order: .reverse)]
    @State private var periodSelection: StatisticsPeriod?
    @State private var periodSortOrder = [KeyPathComparator(\StatisticsPeriodRow.order)]
    /// Colonne visibili e larghezze, come le lascia l'utente: "Mese precedente" parte nascosta.
    @SceneStorage("macStatisticsColumns") private var columnCustomization = TableColumnCustomization<StatisticsCategoryRow>()
    @AppStorage("statisticsIncludesInvestments") private var includesInvestments = false
    @Environment(AppRouter.self) private var router

    init(repositories: HistoryRepositories) {
        _model = State(initialValue: StatisticsModel(period: .month(YearMonth(containing: Date())), repositories: repositories))
    }

    var body: some View {
        VStack(spacing: 0) {
            summary
            Divider()
            panels
            bottom
        }
        .overlay {
            if model.loadFailed, model.totals.isEmpty {
                ContentUnavailableView(
                    "Dati non disponibili",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Non è stato possibile caricare i dati.")
                )
            }
        }
        .navigationTitle("Statistiche")
        .toolbar { toolbarContent }
        .modifier(StatisticsObservations(model: model, acceptsPendingPeriod: true))
        .task(id: model.period) { await model.observePreviousTotals() }
        // Andamento e tabelle di mesi e anni seguono "Includi investimenti", come il resto delle Statistiche.
        .task(id: model.includesInvestments) { await model.observeMonthlyTotals() }
        .task(id: model.includesInvestments) { await model.observeYearlyTotals() }
        .onChange(of: model.granularity) {
            if model.granularity == .month { bottomTable = .categories }
        }
    }

    private var currency: String? {
        model.currency
    }

    private func money(_ value: Int64, signed: Bool = false) -> String {
        guard let currency else { return "" }
        return MoneyFormat.string(minorUnits: value, currency: currency, signed: signed)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Picker("Mese o anno", selection: Bindable(model).granularity) {
                Text("Mese").tag(StatisticsModel.Granularity.month)
                Text("Anno").tag(StatisticsModel.Granularity.year)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Button("Periodo precedente", systemImage: "chevron.left", action: model.goToPrevious)
                .disabled(!model.canGoToPrevious)
            periodMenu
            Button("Periodo successivo", systemImage: "chevron.right", action: model.goToNext)
                .disabled(!model.canGoToNext)
        }
        ToolbarItem(placement: .primaryAction) {
            Picker("Tipo", selection: Bindable(model).kind) {
                Text("Uscite").tag(OperationKind.expense)
                Text("Entrate").tag(OperationKind.income)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        ToolbarItem(placement: .primaryAction) {
            // Lo esegue la radice dell'app, come gli altri export (§ 10.5).
            Button("Esporta CSV…", systemImage: "square.and.arrow.up") {
                router.dataTransferRequest = .exportReport(model.period, includesInvestments: model.includesInvestments)
            }
            .help("Esporta il report del periodo in CSV")
            .disabled(model.totals.isEmpty)
        }
    }

    private var periodMenu: some View {
        Menu(model.title) {
            Button("Periodo corrente", action: model.goToCurrentPeriod)
                .disabled(model.isCurrentPeriod)
            Picker("Scegli il periodo", selection: Binding(get: { model.period }, set: { model.show($0) })) {
                ForEach(model.recentPeriods, id: \.self) { period in
                    Text(StatisticsModel.title(of: period)).tag(period)
                }
            }
            .pickerStyle(.inline)
        }
        .accessibilityLabel("Periodo")
        .accessibilityValue(model.title)
    }

    // MARK: Riepilogo

    /// Totale, variazione sulla media in percentuale e in euro, la media stessa e "Includi investimenti".
    private var summary: some View {
        HStack(alignment: .center, spacing: 28) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summaryTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(money(model.total))
                    .font(.title.bold())
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            if let change = model.totalChange, let comparison = model.comparison, let average = model.averageTotal {
                comparisonBlock(change: change, comparison: comparison, average: average)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.averageTitle(comparison))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(money(average))
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .help(ComparisonText.explanation(comparison: comparison, average: money(average)))
            }
            Spacer(minLength: 0)
            if model.investmentAmount > 0 {
                Toggle(isOn: $includesInvestments) {
                    Text("Includi investimenti (\(money(model.investmentAmount)))")
                }
                .toggleStyle(.checkbox)
                .help(model.kind == .expense ? "Acquisti di asset tra le uscite" : "Vendite di asset tra le entrate")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    /// "↓ 8% (−115,30 €)"; senza nulla prima, la frase di Home e Statistiche.
    private func comparisonBlock(change: PercentChange, comparison: PeriodComparison, average: Int64) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Variazione")
                .font(.caption)
                .foregroundStyle(.secondary)
            Group {
                if change == .new {
                    Text(ComparisonText.summary(change, comparison: comparison))
                } else {
                    let badge = ComparisonText.badge(change, comparison: comparison)
                    Text(model.totalDifference.map { "\(badge) (\(money($0, signed: true)))" } ?? badge)
                }
            }
            .font(.title3.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(ComparisonText.color(change, kind: model.kind))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Variazione")
        .accessibilityValue(ComparisonText.spoken(change, comparison: comparison))
        .help(ComparisonText.explanation(comparison: comparison, average: money(average)))
    }

    private var summaryTitle: String {
        let name = DayFormat.periodName(model.period)
        return model.kind == .expense ? String(localized: "Uscite di \(name)") : String(localized: "Entrate di \(name)")
    }

    /// "Media 3 mesi", "Novembre" con un solo mese di storico, "2025" per un anno.
    static func averageTitle(_ comparison: PeriodComparison) -> String {
        let first = comparison.periods.first.map { DayFormat.periodName($0) } ?? ""
        guard comparison.isMonthly else { return first }
        let count = comparison.periods.count
        return count == 1 ? first.capitalized : String(localized: "Media \(count) mesi")
    }

    // MARK: Riquadri

    private var panels: some View {
        HStack(alignment: .top, spacing: 20) {
            GroupBox {
                categoryBars
                    .frame(maxWidth: .infinity)
                    .frame(height: DesignMetrics.chartHeight + 16)
            } label: {
                Text(model.kind == .expense ? "Uscite per categoria" : "Entrate per categoria")
            }
            GroupBox {
                if let currency {
                    MonthsChart(months: model.trendMonths, currency: currency)
                }
            } label: {
                Text(model.granularity == .month ? String(localized: "Ultimi 12 mesi") : String(localized: "Mesi del \(String(model.month.year))"))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    /// Le categorie in barre ordinate, con la variazione (S3). Un clic apre i movimenti, come il doppio clic nella tabella,
    /// anche per acquisti e vendite di asset.
    @ViewBuilder
    private var categoryBars: some View {
        if model.rows.isEmpty {
            if model.hasLoaded {
                ContentUnavailableView(
                    model.kind == .expense ? "Nessuna uscita" : "Nessuna entrata",
                    systemImage: "chart.bar.xaxis",
                    description: Text(model.title)
                )
            }
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(model.rows) { row in
                        categoryBar(row)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    @ViewBuilder
    private func categoryBar(_ row: CategoryTotal) -> some View {
        let change = model.change(of: row)
        let content = HStack(spacing: 10) {
            Text(row.name)
                .lineLimit(1)
                .frame(width: 120, alignment: .leading)
            ProportionBar([ProportionBar.Segment(fraction: model.barLength(of: row), color: row.color)], height: 10)
            Text(money(row.amount))
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 96, alignment: .trailing)
            Text(changeText(change))
                .monospacedDigit()
                .foregroundStyle(change.map { ComparisonText.color($0, kind: row.kind) } ?? .secondary)
                .frame(width: 64, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityValue(accessibilityValue(row, change: change))
        Button {
            open(model.route(for: row))
        } label: {
            content
        }
        .buttonStyle(.plain)
        .accessibilityHint("Mostra i movimenti")
    }

    private func changeText(_ change: PercentChange?) -> String {
        guard let change, let comparison = model.comparison else { return "" }
        return ComparisonText.badge(change, comparison: comparison)
    }

    private func accessibilityValue(_ row: CategoryTotal, change: PercentChange?) -> String {
        var parts = [money(row.amount), model.share(of: row).formatted(.percent.precision(.fractionLength(0...1)))]
        if let change, let comparison = model.comparison {
            parts.append(ComparisonText.spoken(change, comparison: comparison))
        }
        return parts.joined(separator: ", ")
    }

    // MARK: Tabelle

    private var visibleTable: BottomTable {
        model.granularity == .year ? bottomTable : .categories
    }

    private var bottom: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.granularity == .year {
                Picker("Tabella", selection: $bottomTable) {
                    Text("Categorie").tag(BottomTable.categories)
                    Text("Mesi").tag(BottomTable.months)
                    Text("Anni").tag(BottomTable.years)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            switch visibleTable {
            case .categories:
                categoryTable
            case .months:
                periodTable(model.monthsOfYear.map(StatisticsPeriodRow.init), title: "Mese")
            case .years:
                periodTable(model.yearlyTotals.map(StatisticsPeriodRow.init), title: "Anno")
            }
            Text(footnote)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private var footnote: LocalizedStringKey {
        switch visibleTable {
        case .categories: "Doppio clic su una categoria per vederne i movimenti."
        case .months: "Doppio clic su un mese per aprirlo nei Movimenti."
        case .years: "Doppio clic su un anno per vederne i mesi."
        }
    }

    private var categoryRows: [StatisticsCategoryRow] {
        model.rows
            .map { row in
                StatisticsCategoryRow(
                    total: row,
                    share: model.share(of: row),
                    average: model.average(of: row),
                    previous: model.previousAmount(of: row),
                    change: model.change(of: row)
                )
            }
            .sorted(using: categorySortOrder)
    }

    private var averageColumnTitle: String {
        model.comparison.map(Self.averageTitle) ?? String(localized: "Media")
    }

    private var previousColumnTitle: String {
        model.granularity == .month ? String(localized: "Mese precedente") : String(localized: "Anno precedente")
    }

    private var categoryTable: some View {
        Table(
            categoryRows,
            selection: $categorySelection,
            sortOrder: $categorySortOrder,
            columnCustomization: $columnCustomization
        ) {
            TableColumn("Categoria", value: \.name) { row in
                Label {
                    Text(row.name)
                        .lineLimit(1)
                } icon: {
                    Image(systemName: row.total.category?.symbol ?? "chart.line.uptrend.xyaxis")
                        .foregroundStyle(row.total.color)
                }
            }
            .width(min: 120, ideal: 180)
            .customizationID("category")
            TableColumn("Movimenti", value: \.count) { row in
                Text(row.count, format: .number)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 80)
            .customizationID("count")
            TableColumn("Importo", value: \.amount) { row in
                amountCell(row.amount)
            }
            .width(min: 80, ideal: 110)
            .customizationID("amount")
            TableColumn("Quota", value: \.share) { row in
                Text(row.share, format: .percent.precision(.fractionLength(1)))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 50, ideal: 70)
            .customizationID("share")
            TableColumn(averageColumnTitle, value: \.averageSortKey) { row in
                optionalAmountCell(row.average)
            }
            .width(min: 80, ideal: 110)
            .customizationID("average")
            TableColumn(previousColumnTitle, value: \.previousSortKey) { row in
                optionalAmountCell(row.previous)
            }
            .width(min: 80, ideal: 110)
            .customizationID("previous")
            .defaultVisibility(.hidden)
            TableColumn("Variazione", value: \.changeSortKey) { row in
                Text(changeText(row.change))
                    .monospacedDigit()
                    .foregroundStyle(row.change.map { ComparisonText.color($0, kind: row.total.kind) } ?? .secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 80)
            .customizationID("change")
        }
        .contextMenu(forSelectionType: CategoryTotal.ID.self) { ids in
            if let route = route(for: ids) {
                Button("Mostra i movimenti") { open(route) }
            }
        } primaryAction: { ids in
            if let route = route(for: ids) { open(route) }
        }
    }

    /// Dove porta una sola riga scelta: la categoria, o gli acquisti o le vendite di asset.
    private func route(for ids: Set<CategoryTotal.ID>) -> HistoryRoute? {
        guard ids.count == 1, let id = ids.first, let row = model.rows.first(where: { $0.id == id }) else { return nil }
        return model.route(for: row)
    }

    private func periodTable(_ rows: [StatisticsPeriodRow], title: LocalizedStringKey) -> some View {
        Table(rows.sorted(using: periodSortOrder), selection: $periodSelection, sortOrder: $periodSortOrder) {
            TableColumn(title, value: \.order) { row in
                Text(row.title)
            }
            .width(min: 100, ideal: 160)
            TableColumn("Entrate", value: \.income) { row in
                amountCell(row.income, color: .income)
            }
            TableColumn("Uscite", value: \.expense) { row in
                amountCell(row.expense, color: .expense)
            }
            TableColumn("Saldo", value: \.balance) { row in
                amountCell(row.balance, color: row.balance < 0 ? .expense : .primary, signed: true)
            }
        }
        .contextMenu(forSelectionType: StatisticsPeriod.self) { periods in
            if periods.count == 1, let period = periods.first {
                Button(openTitle(period)) { open(period) }
            }
        } primaryAction: { periods in
            if periods.count == 1, let period = periods.first { open(period) }
        }
    }

    private func openTitle(_ period: StatisticsPeriod) -> LocalizedStringKey {
        switch period {
        case .month: "Mostra nei Movimenti"
        case .year: "Mostra i mesi"
        }
    }

    private func amountCell(_ value: Int64, color: Color = .primary, signed: Bool = false) -> some View {
        Text(money(value, signed: signed))
            .monospacedDigit()
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder
    private func optionalAmountCell(_ value: Int64?) -> some View {
        if let value {
            amountCell(value, color: .secondary)
        } else {
            Text("—")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    // MARK: Azioni

    /// I movimenti di una riga nel periodo, sopra le Statistiche: "Indietro" riporta qui.
    private func open(_ route: HistoryRoute) {
        router.historyPath = [route]
    }

    /// Un mese si apre nei Movimenti; un anno mostra i suoi mesi.
    private func open(_ period: StatisticsPeriod) {
        switch period {
        case .month(let month):
            router.showMovements(in: month)
        case .year:
            model.show(period)
            bottomTable = .months
        }
    }
}
#endif
