import Charts
import Core
import DesignSystem
import Foundation
import Observation
import SwiftUI

/// Statistiche (§ 8.10): entrate o uscite di un mese o di un anno, divise per categoria.
@MainActor
@Observable
final class StatisticsModel {
    enum Granularity: Hashable {
        case month
        case year
    }

    /// Il mese resta anche guardando un anno: tornando al mese si ritrova quello di prima, nell'anno scelto.
    private(set) var month: YearMonth
    var granularity: Granularity
    var kind: OperationKind = .expense
    /// Acquisti e vendite di asset tra le categorie: spento di default, perché non sono spese né guadagni
    /// (MIGLIORIE-GRAFICHE S4). La vista lo tiene allineato alla preferenza salvata.
    var includesInvestments = false
    private(set) var totals: [CategoryTotal] = []
    private(set) var currency: String?
    private(set) var hasLoaded = false
    private(set) var loadFailed = false

    private let repositories: HistoryRepositories
    private let currentMonth: YearMonth

    init(period: StatisticsPeriod, repositories: HistoryRepositories, now: Date = Date(), calendar: Calendar = .current) {
        let current = YearMonth(containing: now, calendar: calendar)
        self.repositories = repositories
        currentMonth = current
        switch period {
        case .month(let month):
            self.month = month
            granularity = .month
        case .year(let year):
            // L'anno in corso parte dal mese corrente, un anno passato da dicembre.
            month = YearMonth(year: year, month: year == current.year ? current.month : 12) ?? current
            granularity = .year
        }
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

    /// Le righe del tipo scelto, dalla più alta. Senza investimenti, se esclusi.
    var rows: [CategoryTotal] {
        totals.filter { $0.kind == kind && (includesInvestments || !$0.isInvestment) }
    }

    /// Acquisti (tra le uscite) o vendite (tra le entrate) di asset del periodo: l'importo che l'interruttore
    /// aggiunge o toglie. Zero se non ce ne sono, e allora l'interruttore non serve.
    var investmentAmount: Int64 {
        totals.filter { $0.kind == kind && $0.isInvestment }.reduce(0) { $0 + $1.amount }
    }

    var total: Int64 {
        rows.reduce(0) { $0 + $1.amount }
    }

    /// Quota di `row` sul totale del tipo, tra 0 e 1.
    func share(of row: CategoryTotal) -> Double {
        total > 0 ? Double(row.amount) / Double(total) : 0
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
    @Environment(AppRouter.self) private var router
    /// Ricordata tra un'apertura e l'altra, e uguale per mesi, anni e report CSV (S4).
    @AppStorage("statisticsIncludesInvestments") private var includesInvestments = false

    init(period: StatisticsPeriod, repositories: HistoryRepositories) {
        _model = State(initialValue: StatisticsModel(period: period, repositories: repositories))
    }

    var body: some View {
        @Bindable var model = model
        List {
            Section {
                Picker("Periodo", selection: $model.granularity) {
                    Text("Mese").tag(StatisticsModel.Granularity.month)
                    Text("Anno").tag(StatisticsModel.Granularity.year)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowSeparator(.hidden)
                periodSelector
                Picker("Tipo", selection: $model.kind) {
                    Text("Uscite").tag(OperationKind.expense)
                    Text("Entrate").tag(OperationKind.income)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if let currency = model.currency, model.investmentAmount > 0 {
                    investmentsToggle(currency: currency)
                }
            }

            if let currency = model.currency, !model.rows.isEmpty {
                Section {
                    CategoryShareChart(rows: model.rows, total: model.total, kind: model.kind, currency: currency)
                }
                Section {
                    ForEach(model.rows, id: \.id) { row in
                        CategoryTotalRow(row: row, share: model.share(of: row), currency: currency)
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
                        systemImage: "chart.pie",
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
        .task(id: model.period) { await model.observeTotals() }
        .task { await model.observeCurrency() }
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

    /// Come il selettore del mese in Home (§ 8.2): il titolo riporta al periodo corrente.
    private var periodSelector: some View {
        HStack {
            arrow("Periodo precedente", systemImage: "chevron.left", action: model.goToPrevious)
                .disabled(!model.canGoToPrevious)
            Spacer()
            Button(action: model.goToCurrentPeriod) {
                Text(model.title)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
            }
            .accessibilityHint(model.isCurrentPeriod ? "" : "Torna al periodo corrente")
            Spacer()
            arrow("Periodo successivo", systemImage: "chevron.right", action: model.goToNext)
                .disabled(!model.canGoToNext)
        }
        .buttonStyle(.borderless)
        .listRowSeparator(.hidden)
    }

    /// Area toccabile di 44 punti, come chiedono le HIG, anche se l'icona è piccola.
    private func arrow(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }
}

extension CategoryTotal {
    /// Una riga per categoria, e una per tipo tra quelle degli asset.
    var id: String {
        category.map { $0.id.rawValue.uuidString } ?? "asset-\(kind.rawValue)"
    }

    var color: Color {
        category?.color.color ?? .investment
    }
}

/// Ciambella delle quote, con il totale al centro.
private struct CategoryShareChart: View {
    let rows: [CategoryTotal]
    let total: Int64
    let kind: OperationKind
    let currency: String

    var body: some View {
        Chart(rows, id: \.id) { row in
            SectorMark(
                angle: .value("Importo", Double(row.amount)),
                innerRadius: .ratio(0.62),
                angularInset: 1.5
            )
            .foregroundStyle(row.color)
            .cornerRadius(3)
            .accessibilityLabel(row.name)
            .accessibilityValue(MoneyFormat.string(minorUnits: row.amount, currency: currency))
        }
        .chartBackground { _ in
            VStack(spacing: 2) {
                Text(kind == .expense ? "Uscite" : "Entrate")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(MoneyFormat.string(minorUnits: total, currency: currency))
                    .font(.title3.bold())
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .padding(.horizontal, 48)
            .accessibilityElement(children: .combine)
        }
        .frame(height: DesignMetrics.chartHeight)
        .padding(.vertical, 8)
    }
}

/// Categoria, numero di movimenti, importo e quota sul totale.
private struct CategoryTotalRow: View {
    let row: CategoryTotal
    let share: Double
    let currency: String

    var body: some View {
        HStack(spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .lineLimit(1)
                Text(row.count == 1 ? "1 movimento" : "\(row.count) movimenti")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(MoneyFormat.string(minorUnits: row.amount, currency: currency))
                    .monospacedDigit()
                    .lineLimit(1)
                Text(share, format: .percent.precision(.fractionLength(0...1)))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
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
