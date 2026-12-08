import Charts
import Core
import SwiftUI

/// Il patrimonio, o il saldo, con l'andamento degli ultimi mesi (MIGLIORIE-GRAFICHE C2): il numero grande, la
/// variazione ("+1.840,00 € in 6 mesi"), il grafico e sotto i riquadri (liquidità e investimenti, o entrate e uscite
/// del mese). Su iPhone e iPad sta in una riga di elenco; nel Riepilogo del Mac con il grafico più alto e gli assi.
public struct NetWorthCard: View {
    /// Un riquadro sotto il grafico.
    public struct Figure: Identifiable {
        public let title: String
        public let amount: Int64
        public let color: Color

        public var id: String { title }

        public init(_ title: String, amount: Int64, color: Color = .primary) {
            self.title = title
            self.amount = amount
            self.color = color
        }
    }

    private let title: String
    private let amount: Int64
    private let trend: NetWorthTrend?
    private let monthCount: Int
    private let currency: String
    private let figures: [Figure]
    private let style: NetWorthChart.Style

    public init(
        title: String,
        amount: Int64,
        trend: NetWorthTrend?,
        monthCount: Int,
        currency: String,
        figures: [Figure],
        style: NetWorthChart.Style = .compact
    ) {
        self.title = title
        self.amount = amount
        self.trend = trend
        self.monthCount = monthCount
        self.currency = currency
        self.figures = figures
        self.style = style
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let trend {
                        Text(changeText(trend.change))
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(changeColor(trend.change))
                    }
                }
                Text(MoneyFormat.string(minorUnits: amount, currency: currency, signed: true))
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                    .foregroundStyle(amount < 0 ? Color.expense : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            if let trend, trend.points.count > 1 {
                NetWorthChart(points: trend.points, currency: currency, style: style)
            }
            if !figures.isEmpty {
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    ForEach(Array(stride(from: 0, to: figures.count, by: 2)), id: \.self) { start in
                        GridRow {
                            ForEach(figures[start..<min(start + 2, figures.count)]) { figure in
                                tile(figure)
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func tile(_ figure: Figure) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(figure.title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(MoneyFormat.string(minorUnits: figure.amount, currency: currency))
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(figure.color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: DesignMetrics.cornerRadius))
        .accessibilityElement(children: .combine)
    }

    /// "+1.840,00 € in 6 mesi", "Invariato in 6 mesi".
    private func changeText(_ change: Int64) -> String {
        guard change != 0 else { return String(localized: "Invariato in \(monthCount) mesi") }
        let amount = MoneyFormat.string(minorUnits: change, currency: currency, signed: true)
        return String(localized: "\(amount) in \(monthCount) mesi")
    }

    private func changeColor(_ change: Int64) -> Color {
        change > 0 ? .income : change < 0 ? .expense : .secondary
    }
}

/// L'andamento del patrimonio a fine mese, ad area con la linea sopra (C2). Toccando o passando sopra un mese si
/// vedono totale, liquidità, investimenti e, se c'erano asset senza prezzo, quanti valevano il costo di carico.
public struct NetWorthChart: View {
    public enum Style {
        /// Senza assi, basso: dentro un riquadro su iPhone e iPad.
        case compact
        /// Con gli assi: Riepilogo e conto del Mac.
        case full
    }

    private let points: [MonthNetWorth]
    private let currency: String
    private let style: Style
    @State private var selectedDate: Date?

    public init(points: [MonthNetWorth], currency: String, style: Style) {
        self.points = points
        self.currency = currency
        self.style = style
    }

    public var body: some View {
        let domain = valueDomain
        Chart {
            ForEach(points) { point in
                AreaMark(
                    x: .value("Mese", Self.date(point.month)),
                    yStart: .value("Base", domain.lowerBound),
                    yEnd: .value("Patrimonio", Self.plotted(point.total))
                )
                .foregroundStyle(Color.accentColor.opacity(0.12))
                LineMark(
                    x: .value("Mese", Self.date(point.month)),
                    y: .value("Patrimonio", Self.plotted(point.total))
                )
                .foregroundStyle(Color.accentColor)
                .lineStyle(StrokeStyle(lineWidth: 2.2))
                .accessibilityLabel(DayFormat.monthTitle(point.month))
                .accessibilityValue(accessibilityValue(point))
            }
            if let selected {
                RuleMark(x: .value("Mese", Self.date(selected.month)))
                    .foregroundStyle(.secondary.opacity(0.4))
                    // Con gli assi il grafico è alto abbastanza: il tooltip resta dentro, perché sul Mac la riga
                    // dell'elenco taglia ciò che esce. Quello compatto è troppo basso, e il tooltip sale sul riquadro.
                    .annotation(
                        position: .top,
                        overflowResolution: .init(x: .fit(to: .chart), y: style == .full ? .fit(to: .chart) : .disabled)
                    ) {
                        tooltip(selected)
                    }
                PointMark(
                    x: .value("Mese", Self.date(selected.month)),
                    y: .value("Patrimonio", Self.plotted(selected.total))
                )
                .foregroundStyle(Color.accentColor)
            }
        }
        .chartYScale(domain: domain)
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            AxisMarks(values: .stride(by: .month, count: points.count > 6 ? 2 : 1)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        // Nel riquadro compatto niente assi: conta la forma della linea, i valori sono nel tooltip.
        .chartXAxis(style == .compact ? .hidden : .automatic)
        .chartYAxis(style == .compact ? .hidden : .automatic)
        .frame(height: style == .compact ? 56 : 160)
        .accessibilityLabel("Andamento negli ultimi \(points.count) mesi")
    }

    /// Il mese più vicino al punto toccato.
    private var selected: MonthNetWorth? {
        guard let selectedDate else { return nil }
        return points.min { lhs, rhs in
            abs(Self.date(lhs.month).timeIntervalSince(selectedDate)) < abs(Self.date(rhs.month).timeIntervalSince(selectedDate))
        }
    }

    /// Dal minimo al massimo, con un po' di margine: con la base a zero una variazione piccola sarebbe una linea piatta.
    private var valueDomain: ClosedRange<Double> {
        let values = points.map { Self.plotted($0.total) }
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let margin = max((high - low) * 0.15, max(abs(high), 1) * 0.01)
        return (low - margin)...(high + margin)
    }

    private func tooltip(_ point: MonthNetWorth) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(DayFormat.monthTitle(point.month))
                .font(.caption.bold())
            Text(MoneyFormat.string(minorUnits: point.total, currency: currency, signed: true))
            if point.investments != 0 {
                Text("Liquidità \(MoneyFormat.string(minorUnits: point.liquidity, currency: currency, signed: true))")
                Text("Investimenti \(MoneyFormat.string(minorUnits: point.investments, currency: currency))")
            }
            ForEach(notes(point), id: \.self) { note in
                Text(note)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .monospacedDigit()
        .chartTooltip()
    }

    /// Come sono valutati gli asset senza un prezzo di quel mese.
    private func notes(_ point: MonthNetWorth) -> [String] {
        var notes: [String] = []
        if point.openingPricedAssets == 1 {
            notes.append(String(localized: "1 asset valutato al prezzo del giorno del carico"))
        } else if point.openingPricedAssets > 1 {
            notes.append(String(localized: "\(point.openingPricedAssets) asset valutati al prezzo del giorno del carico"))
        }
        if point.costValuedAssets == 1 {
            notes.append(String(localized: "1 asset valutato al costo di carico"))
        } else if point.costValuedAssets > 1 {
            notes.append(String(localized: "\(point.costValuedAssets) asset valutati al costo di carico"))
        }
        return notes
    }

    private func accessibilityValue(_ point: MonthNetWorth) -> String {
        ([MoneyFormat.string(minorUnits: point.total, currency: currency)] + notes(point)).joined(separator: ", ")
    }

    private static func date(_ month: YearMonth) -> Date {
        month.firstDay.date(in: .current) ?? Date()
    }

    /// Charts non disegna `Decimal`: il valore in valuta come `Double`, solo per il grafico.
    private static func plotted(_ minorUnits: Int64) -> Double {
        (MinorUnits.decimal(minorUnits) as NSDecimalNumber).doubleValue
    }
}
