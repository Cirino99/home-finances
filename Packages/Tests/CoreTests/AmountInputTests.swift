import Foundation
import Testing
@testable import Core

struct AmountInputTests {
    @Test(arguments: [
        ("12,50", 1250), ("12.50", 1250), ("12,5", 1250), ("12", 1200), ("0,01", 1), ("0", 0), (" 7 ", 700),
    ] as [(String, Int64)])
    func parsesValidText(text: String, expected: Int64) {
        #expect(AmountInput.minorUnits(from: text) == expected)
    }

    @Test(arguments: ["", " ", "abc", "12,", ",5", "1.234", "1,234", "1.000,50", "12,345", "-5", "1e3", "١٢"])
    func rejectsInvalidText(text: String) {
        #expect(AmountInput.minorUnits(from: text) == nil)
    }

    @Test func formatsWithoutGroupingAndWithLocaleSeparator() {
        #expect(AmountInput.text(minorUnits: 123450, locale: Locale(identifier: "it_IT")) == "1234,50")
        #expect(AmountInput.text(minorUnits: 123450, locale: Locale(identifier: "en_US")) == "1234.50")
    }

    @Test func formattedTextParsesBack() {
        let text = AmountInput.text(minorUnits: 4520, locale: Locale(identifier: "it_IT"))
        #expect(AmountInput.minorUnits(from: text) == 4520)
    }
}

@MainActor
struct AppRouterTests {
    @Test func opensEditorFromAnyPoint() {
        let router = AppRouter()
        router.newOperation(kind: .income)
        #expect(router.editor == .new(kind: .income))

        let id = OperationID()
        router.editor = .edit(id)
        #expect(router.editor == .edit(id))
    }

    @Test func showAllOperationsGoesToHistoryRoot() throws {
        let router = AppRouter()
        router.historyPath = [.year(2026)]
        router.historySegment = .years
        router.showAllOperations()
        #expect(router.selectedTab == .history)
        #expect(router.historySegment == .operations)
        #expect(router.historyPath.isEmpty)
    }

    @Test func searchOpensOperationsInHistory() {
        let router = AppRouter()
        router.historySegment = .years
        router.requestSearch()
        #expect(router.selectedTab == .history)
        #expect(router.historySegment == .operations)
        #expect(router.isSearchPending)
    }

    @Test func lockClosesEditorAndKeepsPosition() {
        let router = AppRouter()
        router.selectedTab = .history
        router.historyPath = [.year(2026)]
        router.newOperation()

        router.dismissPresentations()

        #expect(router.editor == nil)
        #expect(router.selectedTab == .history)
        #expect(router.historyPath == [.year(2026)])
    }
}

/// Tastierino dell'inserimento rapido (MIGLIORIE-GRAFICHE G3).
struct AmountKeypadTests {
    func type(_ keys: [AmountKey], from text: String = "") -> String {
        keys.reduce(text) { AmountInput.applying($1, to: $0, separator: ",") }
    }

    @Test func typesDigitsAndOneSeparator() {
        #expect(type([.digit(6), .digit(2), .decimalSeparator, .digit(3)]) == "62,3")
        #expect(type([.digit(6), .decimalSeparator, .decimalSeparator, .digit(5)]) == "6,5")
    }

    @Test func atMostTwoDecimals() {
        #expect(type([.digit(1), .decimalSeparator, .digit(2), .digit(3), .digit(4)]) == "1,23")
    }

    @Test func separatorFirstAddsZero() {
        #expect(type([.decimalSeparator, .digit(5)]) == "0,5")
    }

    @Test func leadingZeroIsReplaced() {
        #expect(type([.digit(0), .digit(0), .digit(7)]) == "7")
    }

    @Test func deleteRemovesLastCharacter() {
        #expect(type([.delete], from: "12,5") == "12,")
        #expect(type([.delete], from: "") == "")
    }

    @Test func limitsIntegerDigits() {
        let nines = Array(repeating: AmountKey.digit(9), count: AmountInput.maxIntegerDigits + 2)
        #expect(type(nines).count == AmountInput.maxIntegerDigits)
    }

    @Test func respectsAnExistingPointSeparator() {
        #expect(type([.decimalSeparator, .digit(1), .digit(2)], from: "3.4") == "3.41")
    }

    @Test func typedTextIsAValidAmount() {
        #expect(AmountInput.minorUnits(from: type([.digit(6), .digit(2), .decimalSeparator, .digit(3)])) == 6230)
    }
}
