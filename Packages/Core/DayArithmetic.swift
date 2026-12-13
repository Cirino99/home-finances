import Foundation

public extension Day {
    /// Il giorno `days` giorni dopo (o prima, se negativo), attraversando mesi e anni.
    /// Resta nell'intervallo di `YearMonth`: oltre i limiti si ferma al primo o all'ultimo giorno.
    func adding(days: Int) -> Day {
        var result = self
        var remaining = days
        while remaining > 0 {
            if result.day < result.yearMonth.dayCount {
                result = Day(uncheckedYear: result.year, month: result.month, day: result.day + 1)
            } else if let next = result.yearMonth.next {
                result = next.firstDay
            } else {
                return result
            }
            remaining -= 1
        }
        while remaining < 0 {
            if result.day > 1 {
                result = Day(uncheckedYear: result.year, month: result.month, day: result.day - 1)
            } else if let previous = result.yearMonth.previous {
                result = previous.lastDay
            } else {
                return result
            }
            remaining += 1
        }
        return result
    }
}
