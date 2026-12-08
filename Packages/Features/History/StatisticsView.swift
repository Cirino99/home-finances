import Core
import DesignSystem
import SwiftUI

/// Le Statistiche di iPhone e iPad (§ 8.10, MIGLIORIE-GRAFICHE S2, S3, S4): un elenco con periodo e tipo in cima,
/// il riepilogo e le categorie in barre. Sul Mac è `MacStatisticsView`, con gli stessi dati in tabella (M6).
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
        .modifier(StatisticsObservations(model: model, acceptsPendingPeriod: isHistoryRoot))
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
                        Text(StatisticsModel.title(of: period)).tag(period)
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

/// Letture e preferenze comuni alle Statistiche di iPhone e iPad e a quelle del Mac.
struct StatisticsObservations: ViewModifier {
    let model: StatisticsModel
    /// Le Statistiche alla radice applicano il periodo chiesto da fuori, per esempio da "Tutte" in Home.
    let acceptsPendingPeriod: Bool
    @Environment(AppRouter.self) private var router
    /// Ricordata tra un'apertura e l'altra, e uguale per mesi, anni e report CSV (S4).
    @AppStorage("statisticsIncludesInvestments") private var includesInvestments = false

    func body(content: Content) -> some View {
        content
            .onChange(of: includesInvestments, initial: true) {
                model.includesInvestments = includesInvestments
            }
            .onChange(of: router.pendingStatisticsPeriod, initial: true) {
                guard acceptsPendingPeriod, let period = router.pendingStatisticsPeriod else { return }
                router.pendingStatisticsPeriod = nil
                model.show(period)
            }
            .task(id: model.period) { await model.observeTotals() }
            .task(id: model.comparison) { await model.observeComparisonTotals() }
            .task(id: model.comparedRange) { await model.observeComparedTotals() }
            .task { await model.observeFirstMovement() }
            .task { await model.observeCurrency() }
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
