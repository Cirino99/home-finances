import Core
import DesignSystem
import Foundation
import Observation
import SwiftUI

/// Statistiche (§ 8.10): entrate o uscite di un mese o di un anno, divise per categoria, con il confronto con la
/// media degli ultimi 3 mesi o con l'anno precedente (MIGLIORIE-GRAFICHE S2, S3; `docs/CONFRONTO-MEDIA.md`).
@MainActor
@Observable
final class StatisticsModel {
    enum Granularity: Hashable {
        case month
        case year
    }

    /// Mesi e anni proposti nel menu del periodo.
    static let recentMonthCount = 12
    static let recentYearCount = 5

    /// Il mese resta anche guardando un anno: tornando al mese si ritrova quello di prima, nell'anno scelto.
    private(set) var month: YearMonth
    var granularity: Granularity
    var kind: OperationKind = .expense
    /// Acquisti e vendite di asset tra le categorie: spento di default, perché non sono spese né guadagni
    /// (MIGLIORIE-GRAFICHE S4). La vista lo tiene allineato alla preferenza salvata.
    var includesInvestments = false
    private(set) var totals: [CategoryTotal] = []
    /// Con il periodo in corso, gli stessi totali fino a oggi: il valore da confrontare con la media allo stesso
    /// giorno. Le righe mostrano il periodo intero, con i movimenti già registrati per i giorni dopo.
    private(set) var comparedTotals: [CategoryTotal] = []
    /// I giorni di `comparedTotals`: finché non sono quelli di `comparedRange`, il confronto aspetta.
    private var comparedTotalsRange: DayRange?
    /// Totali per categoria sommati sui periodi di `comparison`, da cui medie e variazioni.
    private(set) var comparisonTotals: ComparisonTotals?
    /// Il primo movimento registrato: da lì parte lo storico della media.
    private(set) var firstMovement: Day?
    private(set) var currency: String?
    private(set) var hasLoaded = false
    private(set) var loadFailed = false

    private let repositories: HistoryRepositories
    private let today: Day

    private var currentMonth: YearMonth {
        today.yearMonth
    }

    init(period: StatisticsPeriod, repositories: HistoryRepositories, now: Date = Date(), calendar: Calendar = .current) {
        today = Day(containing: now, calendar: calendar)
        let current = today.yearMonth
        self.repositories = repositories
        month = current
        granularity = .month
        show(period)
    }

    /// La vista riavvia la lettura quando cambia.
    var period: StatisticsPeriod {
        switch granularity {
        case .month: .month(month)
        case .year: .year(month.year)
        }
    }

    var title: String {
        switch period {
        case .month(let month): DayFormat.monthTitle(month)
        case .year(let year): String(year)
        }
    }

    /// I periodi di riferimento: gli ultimi 3 mesi, o l'anno precedente (S2, `docs/CONFRONTO-MEDIA.md`).
    var comparison: PeriodComparison? {
        period.comparison(today: today, firstMovement: firstMovement)
    }

    /// I giorni del valore confrontato: fino a oggi con il periodo in corso. La vista riavvia la lettura quando cambia.
    var comparedRange: DayRange {
        period.range(until: today)
    }

    /// I totali da confrontare: quelli del periodo, o quelli fino a oggi se è in corso; `nil` finché non arrivano.
    private var comparedSource: [CategoryTotal]? {
        if comparedRange == period.range { return totals }
        return comparedTotalsRange == comparedRange ? comparedTotals : nil
    }

    /// I totali di riferimento solo se sono quelli del confronto attuale, non di uno di prima.
    private var currentComparisonTotals: ComparisonTotals? {
        guard let comparisonTotals, comparisonTotals.comparison == comparison else { return nil }
        return comparisonTotals
    }

    /// Le righe del tipo scelto, dalla più alta. Senza investimenti, se esclusi.
    var rows: [CategoryTotal] {
        filtered(totals)
    }

    var total: Int64 {
        rows.reduce(0) { $0 + $1.amount }
    }

    /// La media di riferimento (S2), con lo stesso filtro sugli investimenti del periodo mostrato.
    var averageTotal: Int64? {
        currentComparisonTotals?.average(of: kind, includingInvestments: includesInvestments)
    }

    /// Variazione del totale sulla media degli ultimi periodi; `nil` se non c'è niente né ora né prima.
    var totalChange: PercentChange? {
        guard let comparedSource else { return nil }
        let compared = filtered(comparedSource).reduce(0) { $0 + $1.amount }
        return currentComparisonTotals?.change(of: compared, kind: kind, includingInvestments: includesInvestments)
    }

    /// Variazione di una categoria sulla sua media degli ultimi periodi (S3): "nuova" se allora non c'era.
    func change(of row: CategoryTotal) -> PercentChange? {
        guard let comparedSource else { return nil }
        let compared = comparedSource.first { $0.id == row.id }?.amount ?? 0
        return currentComparisonTotals?.change(of: CategoryTotal(category: row.category, kind: row.kind, amount: compared, count: 0))
    }

    /// Quota di `row` sul totale del tipo, tra 0 e 1.
    func share(of row: CategoryTotal) -> Double {
        total > 0 ? Double(row.amount) / Double(total) : 0
    }

    /// Lunghezza della barra di `row`, tra 0 e 1: relativa alla categoria più alta, così si confrontano (S3).
    func barLength(of row: CategoryTotal) -> Double {
        guard let largest = rows.first?.amount, largest > 0 else { return 0 }
        return Double(row.amount) / Double(largest)
    }

    /// Acquisti (tra le uscite) o vendite (tra le entrate) di asset del periodo: l'importo che l'interruttore
    /// aggiunge o toglie. Zero se non ce ne sono, e allora l'interruttore non serve.
    var investmentAmount: Int64 {
        totals.filter { $0.kind == kind && $0.isInvestment }.reduce(0) { $0 + $1.amount }
    }

    private func filtered(_ totals: [CategoryTotal]) -> [CategoryTotal] {
        totals.filter { $0.kind == kind && (includesInvestments || !$0.isInvestment) }
    }

    // MARK: Periodo

    /// Niente periodi futuri: non avrebbero movimenti da mostrare, salvo quelli già registrati in anticipo.
    var canGoToNext: Bool {
        switch granularity {
        case .month: month < currentMonth
        case .year: month.year < currentMonth.year
        }
    }

    var canGoToPrevious: Bool {
        period.previous != nil
    }

    var isCurrentPeriod: Bool {
        switch granularity {
        case .month: month == currentMonth
        case .year: month.year == currentMonth.year
        }
    }

    /// Le voci del menu del periodo (S2): gli ultimi mesi o anni fino a quello in corso, più quello mostrato
    /// se è più vecchio.
    var recentPeriods: [StatisticsPeriod] {
        var periods: [StatisticsPeriod] = []
        var next: StatisticsPeriod? = switch granularity {
        case .month: .month(currentMonth)
        case .year: .year(currentMonth.year)
        }
        let count = granularity == .month ? Self.recentMonthCount : Self.recentYearCount
        while let candidate = next, periods.count < count {
            periods.append(candidate)
            next = candidate.previous
        }
        if !periods.contains(period) {
            periods.append(period)
        }
        return periods
    }

    func goToNext() {
        guard canGoToNext else { return }
        switch granularity {
        case .month:
            if let next = month.next { month = next }
        case .year:
            // Mai oltre il mese corrente, anche arrivando all'anno in corso.
            if let next = YearMonth(year: month.year + 1, month: month.month) { month = min(next, currentMonth) }
        }
    }

    func goToPrevious() {
        switch granularity {
        case .month:
            if let previous = month.previous { month = previous }
        case .year:
            if let previous = YearMonth(year: month.year - 1, month: month.month) { month = previous }
        }
    }

    func goToCurrentPeriod() {
        month = currentMonth
    }

    /// Un mese o un anno scelto dal menu, o chiesto da fuori (per esempio da "Tutte" in Home).
    func show(_ period: StatisticsPeriod) {
        switch period {
        case .month(let month):
            self.month = month
            granularity = .month
        case .year(let year):
            // L'anno in corso parte dal mese corrente, un anno passato da dicembre.
            month = YearMonth(year: year, month: year == currentMonth.year ? currentMonth.month : 12) ?? currentMonth
            granularity = .year
        }
    }

    // MARK: Letture

    func observeTotals() async {
        do {
            for try await value in repositories.operations.observeCategoryTotals(for: period) {
                totals = value
                hasLoaded = true
            }
        } catch {
            loadFailed = true
        }
    }

    /// I totali fino a oggi, solo con il periodo in corso. La vista la riavvia quando cambia `comparedRange`.
    func observeComparedTotals() async {
        guard comparedRange != period.range else {
            comparedTotals = []
            comparedTotalsRange = nil
            return
        }
        let range = comparedRange
        do {
            for try await value in repositories.operations.observeCategoryTotals(in: [range]) {
                comparedTotals = value
                comparedTotalsRange = range
            }
        } catch {
            loadFailed = true
        }
    }

    /// La vista la riavvia quando cambia `comparison`.
    func observeComparisonTotals() async {
        guard let comparison else {
            comparisonTotals = nil
            return
        }
        do {
            for try await value in repositories.operations.observeCategoryTotals(in: comparison.ranges) {
                comparisonTotals = ComparisonTotals(comparison: comparison, sums: value)
            }
        } catch {
            loadFailed = true
        }
    }

    func observeFirstMovement() async {
        do {
            for try await value in repositories.movements.observeFirstMovementDay() {
                firstMovement = value
            }
        } catch {
            loadFailed = true
        }
    }

    func observeCurrency() async {
        do {
            for try await value in repositories.accounts.observeAccounts(includingArchived: true) {
                currency = value.first?.currency
            }
        } catch {
            loadFailed = true
        }
    }
}

struct StatisticsView: View {
    @State private var model: StatisticsModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Quarta vista dello Storico (S1), e non aperta da un mese o da un anno: una categoria apre i suoi movimenti
    /// al posto della selezione, e un periodo chiesto da fuori si applica qui.
    private let isHistoryRoot: Bool
    @Environment(AppRouter.self) private var router
    /// Ricordata tra un'apertura e l'altra, e uguale per mesi, anni e report CSV (S4).
    @AppStorage("statisticsIncludesInvestments") private var includesInvestments = false

    init(period: StatisticsPeriod, repositories: HistoryRepositories, isHistoryRoot: Bool) {
        _model = State(initialValue: StatisticsModel(period: period, repositories: repositories))
        self.isHistoryRoot = isHistoryRoot
    }

    var body: some View {
        List {
            Section {
                controls
            }
            // Il riepilogo solo se c'è qualcosa: per un periodo vuoto basta il messaggio sotto.
            if let currency = model.currency, model.hasLoaded, !model.rows.isEmpty || model.investmentAmount > 0 {
                Section {
                    summary(currency: currency)
                    if model.investmentAmount > 0 {
                        investmentsToggle(currency: currency)
                    }
                }
            }
            if let currency = model.currency, !model.rows.isEmpty {
                Section {
                    ForEach(model.rows, id: \.id) { row in
                        categoryRow(row, currency: currency)
                    }
                }
            } else if model.loadFailed {
                Section {
                    Text("Non è stato possibile caricare i dati.")
                        .foregroundStyle(.secondary)
                }
            } else if model.hasLoaded {
                Section {
                    ContentUnavailableView(
                        model.kind == .expense ? "Nessuna uscita" : "Nessuna entrata",
                        systemImage: "chart.bar.xaxis",
                        description: Text(model.title)
                    )
                }
            }
        }
        .appListStyle()
        .toolbar {
            // Lo esegue la radice dell'app, come gli altri export (§ 10.5).
            ToolbarItem(placement: .primaryAction) {
                Button("Esporta CSV", systemImage: "square.and.arrow.up") {
                    router.dataTransferRequest = .exportReport(model.period, includesInvestments: model.includesInvestments)
                }
                .disabled(model.totals.isEmpty)
            }
        }
        .onChange(of: includesInvestments, initial: true) {
            model.includesInvestments = includesInvestments
        }
        .onChange(of: router.pendingStatisticsPeriod, initial: true) {
            guard isHistoryRoot, let period = router.pendingStatisticsPeriod else { return }
            router.pendingStatisticsPeriod = nil
            model.show(period)
        }
        .task(id: model.period) { await model.observeTotals() }
        .task(id: model.comparison) { await model.observeComparisonTotals() }
        .task(id: model.comparedRange) { await model.observeComparedTotals() }
        .task { await model.observeFirstMovement() }
        .task { await model.observeCurrency() }
    }

    // MARK: Controlli

    /// Periodo e tipo sulla stessa riga (S2); uno sotto l'altro con le dimensioni di testo per l'accessibilità.
    /// Non `ViewThatFits`: nelle righe di un elenco del Mac prova più misure e può bloccare l'elenco.
    private var controls: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    periodMenu
                    kindPicker
                }
            } else {
                HStack(spacing: 12) {
                    periodMenu
                    Spacer(minLength: 0)
                    kindPicker
                        .fixedSize()
                }
            }
        }
        .listRowSeparator(.hidden)
    }

    private var kindPicker: some View {
        @Bindable var model = model
        return Picker("Tipo", selection: $model.kind) {
            Text("Uscite").tag(OperationKind.expense)
            Text("Entrate").tag(OperationKind.income)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    /// Un solo pulsante per il periodo (S2): mese o anno, corrente, precedente e successivo, gli ultimi periodi.
    private var periodMenu: some View {
        @Bindable var model = model
        return Menu {
            Picker("Periodo", selection: $model.granularity) {
                Text("Mese").tag(StatisticsModel.Granularity.month)
                Text("Anno").tag(StatisticsModel.Granularity.year)
            }
            .pickerStyle(.inline)
            Section {
                Button("Periodo corrente", systemImage: "calendar", action: model.goToCurrentPeriod)
                    .disabled(model.isCurrentPeriod)
                Button("Periodo precedente", systemImage: "chevron.left", action: model.goToPrevious)
                    .disabled(!model.canGoToPrevious)
                Button("Periodo successivo", systemImage: "chevron.right", action: model.goToNext)
                    .disabled(!model.canGoToNext)
            }
            Section {
                Picker("Scegli il periodo", selection: Binding(get: { model.period }, set: { model.show($0) })) {
                    ForEach(model.recentPeriods, id: \.self) { period in
                        Text(Self.title(of: period)).tag(period)
                    }
                }
                .pickerStyle(.inline)
            }
        } label: {
            HStack(spacing: 4) {
                Text(model.title)
                    .font(.headline)
                // Su Mac il menu disegna già la sua freccia.
                #if os(iOS)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
                #endif
            }
            .foregroundStyle(Color.primary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Periodo")
        .accessibilityValue(model.title)
    }

    private static func title(of period: StatisticsPeriod) -> String {
        switch period {
        case .month(let month): DayFormat.monthTitle(month)
        case .year(let year): String(year)
        }
    }

    // MARK: Riepilogo

    /// "Uscite di dicembre", il totale e la variazione sulla media o sull'anno precedente (S2).
    private func summary(currency: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text(summaryTitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(MoneyFormat.string(minorUnits: model.total, currency: currency))
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            // Senza storico prima del periodo il confronto non si mostra.
            if let change = model.totalChange, let comparison = model.comparison, let average = model.averageTotal {
                ComparisonLine(
                    change: change,
                    comparison: comparison,
                    kind: model.kind,
                    average: MoneyFormat.string(minorUnits: average, currency: currency)
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summaryTitle: String {
        let name = DayFormat.periodName(model.period)
        return model.kind == .expense ? String(localized: "Uscite di \(name)") : String(localized: "Entrate di \(name)")
    }

    /// "Includi investimenti", con l'importo che aggiunge: acquisti tra le uscite, vendite tra le entrate (S4).
    private func investmentsToggle(currency: String) -> some View {
        Toggle(isOn: $includesInvestments) {
            Text("Includi investimenti")
            Text(model.kind == .expense ? "Acquisti di asset: \(amount(currency))" : "Vendite di asset: \(amount(currency))")
        }
        .tint(.investment)
    }

    private func amount(_ currency: String) -> String {
        MoneyFormat.string(minorUnits: model.investmentAmount, currency: currency)
    }

    // MARK: Categorie

    /// Una categoria apre i suoi movimenti nel periodo (S3). Acquisti e vendite non hanno una categoria da filtrare.
    @ViewBuilder
    private func categoryRow(_ row: CategoryTotal, currency: String) -> some View {
        let content = CategoryBarRow(
            row: row,
            barLength: model.barLength(of: row),
            share: model.share(of: row),
            change: model.change(of: row),
            comparison: model.comparison,
            currency: currency,
            showsDisclosure: row.category != nil
        )
        if let category = row.category {
            Button {
                open(.category(category.id, model.period))
            } label: {
                content
            }
            .buttonStyle(.plain)
            .accessibilityHint("Mostra i movimenti")
        } else {
            content
        }
    }

    private func open(_ route: HistoryRoute) {
        if isHistoryRoot {
            // Su iPad e Mac il primo elemento è la selezione: una categoria prende il posto della precedente.
            router.historyPath = [route]
        } else {
            router.historyPath.append(route)
        }
    }
}

/// Categoria con barra orizzontale, importo, quota e variazione (S3). Le barre sono relative alla categoria più
/// alta, così le lunghezze si confrontano a colpo d'occhio.
private struct CategoryBarRow: View {
    let row: CategoryTotal
    let barLength: Double
    let share: Double
    let change: PercentChange?
    let comparison: PeriodComparison?
    let currency: String
    let showsDisclosure: Bool
    @ScaledMetric(relativeTo: .body) private var barHeight: CGFloat = 6

    var body: some View {
        HStack(spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(row.name)
                        .lineLimit(1)
                    Spacer()
                    Text(MoneyFormat.string(minorUnits: row.amount, currency: currency))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                bar
                HStack {
                    Text(row.count == 1 ? "1 movimento" : "\(row.count) movimenti")
                    Text(share, format: .percent.precision(.fractionLength(0...1)))
                        .monospacedDigit()
                    Spacer()
                    if let change, let comparison {
                        Text(ComparisonText.badge(change, comparison: comparison))
                            .monospacedDigit()
                            .foregroundStyle(ComparisonText.color(change, kind: row.kind))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if showsDisclosure {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityValue(accessibilityValue)
    }

    private var bar: some View {
        ProportionBar([ProportionBar.Segment(fraction: barLength, color: row.color)], height: barHeight)
    }

    private var accessibilityValue: String {
        var parts = [
            MoneyFormat.string(minorUnits: row.amount, currency: currency),
            share.formatted(.percent.precision(.fractionLength(0...1))),
        ]
        if let change, let comparison {
            parts.append(ComparisonText.spoken(change, comparison: comparison))
        }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder
    private var icon: some View {
        if let category = row.category {
            CategoryIcon(symbol: category.symbol, color: category.color)
        } else {
            AssetTradeIcon(kind: row.kind == .expense ? .buy : .sell)
        }
    }
}
