import Foundation

extension Calendar {
    /// Stesso fuso orario, ma gregoriano: date e mesi dell'app sono sempre `YYYY-MM-DD` gregoriani,
    /// anche su un dispositivo con calendario buddista, giapponese o ebraico (che ha 13 mesi).
    var gregorianEquivalent: Calendar {
        guard identifier != .gregorian else { return self }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// Mese di calendario, senza fuso orario.
public struct YearMonth: Hashable, Comparable, Sendable, Codable {
    public let year: Int
    public let month: Int

    public init?(year: Int, month: Int) {
        guard (1...9999).contains(year), (1...12).contains(month) else { return nil }
        self.year = year
        self.month = month
    }

    /// Da `YYYY-MM`.
    public init?(string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 4, parts[1].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]) else { return nil }
        self.init(year: year, month: month)
    }

    /// Mese corrente secondo calendario e fuso orario del dispositivo (§ 6.4).
    public init(containing date: Date, calendar: Calendar = .current) {
        let day = Day(containing: date, calendar: calendar)
        self = day.yearMonth
    }

    public var string: String {
        String(format: "%04d-%02d", year, month)
    }

    public var dayCount: Int {
        switch month {
        case 2: Self.isLeap(year) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    public var firstDay: Day {
        Day(uncheckedYear: year, month: month, day: 1)
    }

    public var lastDay: Day {
        Day(uncheckedYear: year, month: month, day: dayCount)
    }

    public var next: YearMonth? {
        month == 12 ? YearMonth(year: year + 1, month: 1) : YearMonth(year: year, month: month + 1)
    }

    public var previous: YearMonth? {
        month == 1 ? YearMonth(year: year - 1, month: 12) : YearMonth(year: year, month: month - 1)
    }

    public static func < (lhs: YearMonth, rhs: YearMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    private static func isLeap(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }
}

/// Data di un'operazione: un giorno di calendario, così non cambia mese viaggiando (§ 6.1).
public struct Day: Hashable, Comparable, Sendable, Codable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        guard let yearMonth = YearMonth(year: year, month: month),
              (1...yearMonth.dayCount).contains(day) else { return nil }
        self.init(uncheckedYear: year, month: month, day: day)
    }

    /// Da `YYYY-MM-DD`.
    public init?(string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        self.init(year: year, month: month, day: day)
    }

    public init(containing date: Date, calendar: Calendar = .current) {
        let components = calendar.gregorianEquivalent.dateComponents([.year, .month, .day], from: date)
        self.init(
            // Limitato all'intervallo di `YearMonth`, anche per date estreme.
            uncheckedYear: min(max(components.year ?? 1, 1), 9999),
            month: components.month ?? 1,
            day: components.day ?? 1
        )
    }

    /// Senza controlli: solo per valori già validi per costruzione, dentro `Core`.
    init(uncheckedYear year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public var string: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var yearMonth: YearMonth {
        // Valido per costruzione.
        YearMonth(year: year, month: month)!
    }

    /// Mezzanotte di questo giorno nel calendario indicato, per mostrarlo o passarlo a un `DatePicker`.
    public func date(in calendar: Calendar = .current) -> Date? {
        calendar.gregorianEquivalent.date(from: DateComponents(year: year, month: month, day: day))
    }

    public static func < (lhs: Day, rhs: Day) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

/// Periodo delle Statistiche (§ 8.10): un mese o un anno solare.
public enum StatisticsPeriod: Hashable, Sendable {
    case month(YearMonth)
    /// Tra 1 e 9999, come `YearMonth`.
    case year(Int)

    public var firstDay: Day {
        switch self {
        case .month(let month): month.firstDay
        case .year(let year): Day(uncheckedYear: year, month: 1, day: 1)
        }
    }

    public var lastDay: Day {
        switch self {
        case .month(let month): month.lastDay
        case .year(let year): Day(uncheckedYear: year, month: 12, day: 31)
        }
    }

    public var previous: StatisticsPeriod? {
        switch self {
        case .month(let month): month.previous.map(StatisticsPeriod.month)
        case .year(let year): year > 1 ? .year(year - 1) : nil
        }
    }

    public var next: StatisticsPeriod? {
        switch self {
        case .month(let month): month.next.map(StatisticsPeriod.month)
        case .year(let year): year < 9999 ? .year(year + 1) : nil
        }
    }

    /// `true` se il periodo contiene `day`.
    public func contains(_ day: Day) -> Bool {
        firstDay <= day && day <= lastDay
    }
}

/// Intervallo di giorni, estremi compresi.
public struct DayRange: Hashable, Sendable {
    public let first: Day
    public let last: Day

    public init(first: Day, last: Day) {
        self.first = first
        self.last = last
    }
}

/// Il riferimento del confronto (MIGLIORIE-GRAFICHE G2, S2, S3; regole in `docs/CONFRONTO-MEDIA.md`).
///
/// - Mese: la media dei 3 mesi completi prima di quello mostrato, solo quelli dal mese del primo movimento.
///   Con il mese in corso, ciascuno fino allo stesso giorno: il 15 dicembre l'1–15 di settembre, ottobre e
///   novembre.
/// - Anno: l'anno precedente, fino alla stessa data se quello mostrato è in corso.
public struct PeriodComparison: Hashable, Sendable {
    /// Quanti mesi entrano al massimo nella media.
    public static let monthCount = 3

    /// I periodi di riferimento, dal più recente: da 1 a `monthCount` mesi, o un anno.
    public let periods: [StatisticsPeriod]
    /// Un intervallo per periodo, nello stesso ordine.
    public let ranges: [DayRange]
    /// `true` se il periodo mostrato è in corso e gli intervalli si fermano allo stesso giorno.
    public let isPartial: Bool

    /// Media di mesi, o anno precedente.
    public var isMonthly: Bool {
        if case .month = periods.first { true } else { false }
    }

    /// Il giorno a cui si fermano gli intervalli, con il periodo in corso.
    public var lastDay: Day? {
        isPartial ? ranges.first?.last : nil
    }

    /// La media di un importo sommato su tutti gli intervalli, arrotondata. Un periodo senza movimenti
    /// conta 0: si divide sempre per il numero di periodi disponibili.
    public func average(of sum: Int64) -> Int64 {
        guard !periods.isEmpty else { return 0 }
        return Int64((Double(sum) / Double(periods.count)).rounded())
    }
}

public extension StatisticsPeriod {
    var range: DayRange {
        DayRange(first: firstDay, last: lastDay)
    }

    /// Dal primo giorno a `today` se il periodo è in corso, altrimenti tutto il periodo: il valore da confrontare
    /// con la media allo stesso giorno (`docs/CONFRONTO-MEDIA.md`, regola 2). I movimenti con una data futura
    /// già registrati non contano finché non arriva il loro giorno.
    func range(until today: Day) -> DayRange {
        contains(today) && today < lastDay ? DayRange(first: firstDay, last: today) : range
    }

    /// `nil` senza storico prima del periodo: nessun movimento, o il primo registrato dopo i periodi di riferimento.
    func comparison(today: Day, firstMovement: Day?) -> PeriodComparison? {
        guard let firstMovement else { return nil }
        var candidates: [StatisticsPeriod] = []
        switch self {
        case .month:
            var next = previous
            while let candidate = next, candidates.count < PeriodComparison.monthCount {
                candidates.append(candidate)
                next = candidate.previous
            }
        case .year:
            candidates = previous.map { [$0] } ?? []
        }
        // I mesi prima del primo movimento non sono storico: abbasserebbero la media.
        let periods = candidates.filter { $0.lastDay >= firstMovement }
        guard !periods.isEmpty else { return nil }
        let isPartial = contains(today) && today < lastDay
        let ranges = periods.map { period in
            isPartial ? DayRange(first: period.firstDay, last: period.sameDay(as: today)) : period.range
        }
        return PeriodComparison(periods: periods, ranges: ranges, isPartial: isPartial)
    }

    /// Lo stesso giorno di `today` in questo periodo; un giorno che non c'è (31 novembre) diventa l'ultimo del mese.
    private func sameDay(as today: Day) -> Day {
        switch self {
        case .month(let month): Day(clamping: today.day, in: month)
        case .year(let year): Day(clamping: today.day, in: YearMonth(year: year, month: today.month) ?? today.yearMonth)
        }
    }
}

extension Day {
    init(clamping day: Int, in month: YearMonth) {
        self.init(uncheckedYear: month.year, month: month.month, day: min(max(day, 1), month.dayCount))
    }
}

/// Variazione in percentuale tra due importi positivi (MIGLIORIE-GRAFICHE G2, S3).
public enum PercentChange: Equatable, Sendable {
    /// Entro questa percentuale, in più o in meno, il valore è "in linea" con il riferimento.
    public static let inLineThreshold = 2

    /// Prima non c'era nulla: non c'è una percentuale da mostrare.
    case new
    /// Arrotondata all'unità: 0 vuol dire "uguale".
    case percent(Int)

    /// `nil` se non c'è nulla in nessuno dei due periodi.
    public init?(current: Int64, previous: Int64) {
        guard previous > 0 else {
            if current > 0 { self = .new } else { return nil }
            return
        }
        self = .percent(Int((Double(current - previous) / Double(previous) * 100).rounded()))
    }

    /// Tra −2% e +2%: "= media".
    public var isInLine: Bool {
        if case .percent(let value) = self { abs(value) <= Self.inLineThreshold } else { false }
    }
}
