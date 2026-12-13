import Foundation
import Testing
@testable import Core

/// Spostarsi di qualche giorno attraverso mesi e anni (usato dai test di prestazione).
struct DayArithmeticTests {
    func day(_ string: String) throws -> Day {
        try #require(Day(string: string))
    }

    @Test func addingDaysCrossesMonthsAndYears() throws {
        #expect(try day("2026-01-31").adding(days: 1) == day("2026-02-01"))
        #expect(try day("2024-02-28").adding(days: 1) == day("2024-02-29"))
        #expect(try day("2025-02-28").adding(days: 1) == day("2025-03-01"))
        #expect(try day("2026-12-31").adding(days: 1) == day("2027-01-01"))
        #expect(try day("2027-01-01").adding(days: -1) == day("2026-12-31"))
        #expect(try day("2026-11-08").adding(days: -7) == day("2026-11-01"))
        #expect(try day("2026-11-08").adding(days: 0) == day("2026-11-08"))
    }

    @Test func addingDaysStopsAtTheLimits() throws {
        #expect(try day("9999-12-31").adding(days: 1) == day("9999-12-31"))
        #expect(try day("0001-01-01").adding(days: -1) == day("0001-01-01"))
    }
}
