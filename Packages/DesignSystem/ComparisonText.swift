import Core
import SwiftUI

/// Testi e colori del confronto con la media degli ultimi mesi, o con l'anno precedente (MIGLIORIE-GRAFICHE G2,
/// S2, S3; regole in `docs/CONFRONTO-MEDIA.md`). La freccia o la parola ci sono sempre: il colore non basta da solo.
public enum ComparisonText {
    /// Accanto a una categoria: "↑ 12%", "↓ 20%", "= media" (tra −2% e +2%), "nuova".
    public static func badge(_ change: PercentChange, comparison: PeriodComparison) -> String {
        switch change {
        case .new: String(localized: "nuova")
        case _ where change.isInLine:
            comparison.isMonthly ? String(localized: "= media") : "= \(yearName(comparison))"
        case .percent(let value) where value < 0: "↓ \(-value)%"
        case .percent(let value): "↑ \(value)%"
        }
    }

    /// La riga sotto il totale, in Home e nelle Statistiche: "↓ 8% rispetto alla media degli ultimi 3 mesi".
    public static func summary(_ change: PercentChange, comparison: PeriodComparison) -> String {
        switch change {
        case .new:
            String(localized: "Niente \(inReference(comparison)) da confrontare")
        case _ where change.isInLine:
            String(localized: "In linea con \(reference(comparison).withArticle)")
        case .percent:
            "\(badge(change, comparison: comparison)) " + String(localized: "rispetto \(reference(comparison).afterA)")
        }
    }

    /// Per VoiceOver: "12% sopra la media degli ultimi 3 mesi".
    public static func spoken(_ change: PercentChange, comparison: PeriodComparison) -> String {
        switch change {
        case .new: String(localized: "nuova rispetto \(reference(comparison).afterA)")
        case _ where change.isInLine: String(localized: "in linea con \(reference(comparison).withArticle)")
        case .percent(let value) where value < 0: String(localized: "\(-value)% sotto \(reference(comparison).withArticle)")
        case .percent(let value): String(localized: "\(value)% sopra \(reference(comparison).withArticle)")
        }
    }

    /// Il colore del testo: per le uscite salire è rosso e scendere verde, per le entrate il contrario.
    /// Grigio quando è in linea o nuova.
    public static func color(_ change: PercentChange, kind: OperationKind) -> Color {
        guard case .percent(let value) = change, !change.isInLine else { return .secondary }
        let isWorse = (value > 0) == (kind == .expense)
        return isWorse ? .expense : .income
    }

    /// La spiegazione della riga (Home e Statistiche): i periodi usati e la loro media.
    public static func explanation(comparison: PeriodComparison, average: String) -> String {
        let names = comparison.periods.reversed().map { DayFormat.periodName($0) }
        let list = names.formatted(.list(type: .and))
        let single = comparison.periods.count == 1
        switch (comparison.isMonthly, comparison.lastDay) {
        case (true, let last?):
            let days = String(localized: "dall'1 \(toDay(last.day))")
            return single
                ? String(localized: "\(list.capitalized), \(days): \(average).")
                : String(localized: "Media di \(list), \(days) di ogni mese: \(average).")
        case (true, nil):
            return single ? String(localized: "\(list.capitalized): \(average).") : String(localized: "Media di \(list): \(average).")
        case (false, let last?):
            return String(localized: "\(list), fino \(toDay(last.day)) \(DayFormat.periodName(.month(last.yearMonth))): \(average).")
        case (false, nil):
            return String(localized: "\(list): \(average).")
        }
    }

    // MARK: Supporto

    /// "al 15", ma "all'1", "all'8" e "all'11", che si leggono con una vocale.
    private static func toDay(_ day: Int) -> String {
        [1, 8, 11].contains(day) ? "all'\(day)" : "al \(day)"
    }

    /// Il riferimento con l'articolo ("la media degli ultimi 3 mesi", "il 2025") e dopo "rispetto"
    /// ("alla media degli ultimi 3 mesi", "al 2025").
    private struct Reference {
        let withArticle: String
        let afterA: String
    }

    /// "media degli ultimi 3 mesi", "media allo stesso giorno", "media di 2 mesi", "mese precedente", "2025".
    private static func reference(_ comparison: PeriodComparison) -> Reference {
        let isFeminine: Bool
        let noun: String
        if comparison.isMonthly {
            let count = comparison.periods.count
            isFeminine = count > 1
            switch (count == PeriodComparison.monthCount, count == 1, comparison.isPartial) {
            case (true, _, false): noun = String(localized: "media degli ultimi \(count) mesi")
            case (true, _, true): noun = String(localized: "media allo stesso giorno")
            case (false, true, false): noun = String(localized: "mese precedente")
            case (false, true, true): noun = String(localized: "mese precedente allo stesso giorno")
            case (false, false, false): noun = String(localized: "media di \(count) mesi")
            case (false, false, true): noun = String(localized: "media di \(count) mesi allo stesso giorno")
            }
        } else {
            isFeminine = false
            let year = yearName(comparison)
            noun = comparison.isPartial ? String(localized: "\(year) alla stessa data") : year
        }
        return isFeminine
            ? Reference(withArticle: "la \(noun)", afterA: "alla \(noun)")
            : Reference(withArticle: "il \(noun)", afterA: "al \(noun)")
    }

    /// "nei mesi prima" o "nel 2025".
    private static func inReference(_ comparison: PeriodComparison) -> String {
        comparison.isMonthly ? String(localized: "nei mesi prima") : String(localized: "nel \(yearName(comparison))")
    }

    private static func yearName(_ comparison: PeriodComparison) -> String {
        comparison.periods.first.map { DayFormat.periodName($0) } ?? ""
    }
}

/// La riga del confronto sotto un totale (Home e Statistiche). Toccandola si apre una spiegazione breve con i
/// periodi usati e la loro media; su Mac la stessa spiegazione è anche il tooltip.
public struct ComparisonLine: View {
    private let change: PercentChange
    private let comparison: PeriodComparison
    private let kind: OperationKind
    private let average: String
    @State private var isExplaining = false

    /// - Parameter average: la media già formattata, per esempio "1.234,00 €".
    public init(change: PercentChange, comparison: PeriodComparison, kind: OperationKind, average: String) {
        self.change = change
        self.comparison = comparison
        self.kind = kind
        self.average = average
    }

    public var body: some View {
        Button {
            isExplaining = true
        } label: {
            HStack(spacing: 4) {
                Text(ComparisonText.summary(change, comparison: comparison))
                    .foregroundStyle(ComparisonText.color(change, kind: kind))
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            .font(.footnote)
            // Area toccabile di almeno 44 punti, anche se il testo è piccolo (MIGLIORIE-GRAFICHE § 5).
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(explanation)
        .accessibilityLabel(ComparisonText.spoken(change, comparison: comparison))
        .accessibilityHint("Mostra come è calcolata")
        .popover(isPresented: $isExplaining) {
            Text(explanation)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(idealWidth: 280)
                .padding()
                .presentationCompactAdaptation(.popover)
        }
    }

    private var explanation: String {
        ComparisonText.explanation(comparison: comparison, average: average)
    }
}
