import Foundation

public enum MoneyError: Error, Equatable {
    case tooManyDecimals
    case outOfRange
}

/// Conversione tra `Decimal` e unità minori (§ 6.1). Mai `Double`.
///
/// La scala è fissa a 100 per ogni valuta, coerente con il limite di 2 decimali dell'editor (§ 8.5):
/// conta solo che scrittura e lettura usino lo stesso fattore, la formattazione resta quella della valuta.
public enum MinorUnits {
    public static let perUnit = 100

    public static func from(_ value: Decimal) throws -> Int64 {
        try DecimalText.scaled(value, by: Int64(perUnit))
    }

    /// Unità minori più vicine a `value`, per i risultati dei calcoli: valore degli asset, costo di carico.
    public static func rounding(_ value: Decimal) -> Int64 {
        (try? from(DecimalText.rounded(value, scale: 2))) ?? (value < 0 ? .min : .max)
    }

    public static func decimal(_ minorUnits: Int64) -> Decimal {
        Decimal(minorUnits) / Decimal(perUnit)
    }
}

/// Numero scritto dall'utente, per importi, quantità e prezzi.
enum DecimalText {
    /// Cifre con al massimo `maxFractionDigits` decimali. Accetta sia `,` sia `.` come separatore, qualunque
    /// sia la `Locale`, e non ammette separatori delle migliaia: "1.234" con 2 decimali non è valido invece
    /// di diventare 1,23 o 1234.
    static func value(from text: String, maxFractionDigits: Int) -> Decimal? {
        let parts = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: /[.,]/, omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }),
              parts.count == 1 || parts[1].count <= maxFractionDigits
        else { return nil }
        return Decimal(string: parts.joined(separator: "."), locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Valore × `factor`, che deve risultare intero e stare in un `Int64`.
    static func scaled(_ value: Decimal, by factor: Int64) throws -> Int64 {
        var scaled = value * Decimal(factor)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        guard rounded == scaled else { throw MoneyError.tooManyDecimals }
        guard rounded >= Decimal(Int64.min), rounded <= Decimal(Int64.max) else { throw MoneyError.outOfRange }
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    /// Arrotondato a `scale` decimali, a metà verso l'alto in valore assoluto (`.plain`).
    static func rounded(_ value: Decimal, scale: Int) -> Decimal {
        var value = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, scale, .plain)
        return rounded
    }
}

/// Testo del campo importo dell'editor (§ 8.5).
public enum AmountInput {
    /// Cifre con al massimo 2 decimali. Accetta sia `,` sia `.` come separatore, qualunque sia la `Locale`,
    /// e non ammette separatori delle migliaia: "1.234" non è valido invece di diventare 1,23 o 1234.
    public static func minorUnits(from text: String) -> Int64? {
        DecimalText.value(from: text, maxFractionDigits: 2).flatMap { try? MinorUnits.from($0) }
    }

    /// Testo con cui precompilare il campo, con il separatore della `Locale`.
    public static func text(minorUnits: Int64, locale: Locale = .current) -> String {
        MinorUnits.decimal(minorUnits).formatted(
            .number.precision(.fractionLength(2)).grouping(.never).locale(locale)
        )
    }
}

/// Formattazione degli importi con la `Locale` dell'utente (§ 6.4).
public enum MoneyFormat {
    /// `signed`: segno sempre esplicito, anche per i positivi.
    public static func string(
        minorUnits: Int64,
        currency: String,
        locale: Locale = .current,
        signed: Bool = false
    ) -> String {
        let style = Decimal.FormatStyle.Currency(code: currency, locale: locale)
        return MinorUnits.decimal(minorUnits)
            .formatted(signed ? style.sign(strategy: .always()) : style)
    }

    /// Importo di un'operazione, con il segno dato dal tipo: su disco è sempre positivo.
    public static func string(
        amount: Int64,
        kind: OperationKind,
        currency: String,
        locale: Locale = .current
    ) -> String {
        string(minorUnits: kind == .income ? amount : -amount, currency: currency, locale: locale, signed: true)
    }
}

/// Tasto del tastierino dell'inserimento rapido (MIGLIORIE-GRAFICHE G3).
public enum AmountKey: Hashable, Sendable {
    case digit(Int)
    case decimalSeparator
    case delete
}

public extension AmountInput {
    /// Cifre prima dei decimali: fino a 999.999.999, ben oltre qualunque movimento di una famiglia.
    static let maxIntegerDigits = 9

    /// Il testo dopo aver premuto `key`. Al massimo un separatore e due decimali; uno "0" iniziale
    /// lascia il posto alla prima cifra. Un tasto che non si può applicare lascia il testo com'è.
    static func applying(_ key: AmountKey, to text: String, separator: String = Locale.current.decimalSeparator ?? ",") -> String {
        // Un importo già scritto (modifica, incolla) può avere l'altro separatore: `minorUnits` li accetta entrambi.
        let separatorIndex = text.firstIndex { $0 == "," || $0 == "." }
        switch key {
        case .delete:
            return String(text.dropLast())
        case .decimalSeparator:
            guard separatorIndex == nil else { return text }
            return (text.isEmpty ? "0" : text) + separator
        case .digit(let digit):
            guard (0...9).contains(digit) else { return text }
            if let separatorIndex {
                guard text[text.index(after: separatorIndex)...].count < 2 else { return text }
            } else {
                if text == "0" { return String(digit) }
                guard text.count < maxIntegerDigits else { return text }
            }
            return text + String(digit)
        }
    }
}
