import Foundation
import Testing
@testable import Core

struct CSVDocumentTests {
    func makeItem(
        kind: OperationKind = .expense,
        amount: Int64 = 1250,
        note: String? = nil,
        category: String = "Spesa"
    ) throws -> OperationListItem {
        let date = Date(timeIntervalSince1970: 0)
        return OperationListItem(
            operation: FinanceOperation(
                id: OperationID(),
                kind: kind,
                amount: amount,
                currency: "EUR",
                date: try #require(Day(string: "2026-10-30")),
                accountID: AccountID(),
                categoryID: CategoryID(),
                note: note,
                createdAt: date,
                updatedAt: date
            ),
            category: OperationCategory(
                id: CategoryID(),
                name: category,
                kind: kind,
                symbol: "cart",
                color: .green,
                isArchived: false,
                sortOrder: 0,
                createdAt: date,
                updatedAt: date
            ),
            accountName: "Conto principale"
        )
    }

    func lines(_ data: Data) throws -> [String] {
        let text = try #require(String(data: data.dropFirst(3), encoding: .utf8))
        return text.components(separatedBy: "\r\n").filter { !$0.isEmpty }
    }

    @Test func startsWithByteOrderMarkAndHeader() throws {
        let data = CSVDocument.data(for: [])
        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        #expect(try lines(data) == ["data;tipo;importo;valuta;categoria;conto;nota"])
    }

    @Test func writesOperationFieldsWithDecimalComma() throws {
        let rows = try lines(CSVDocument.data(for: [
            makeItem(kind: .expense, amount: 123450, note: "caffè"),
            makeItem(kind: .income, amount: 5, category: "Stipendio"),
        ]))
        #expect(rows[1] == "2026-10-30;Uscita;1234,50;EUR;Spesa;Conto principale;caffè")
        #expect(rows[2] == "2026-10-30;Entrata;0,05;EUR;Stipendio;Conto principale;")
    }

    @Test func writesTransferAsSingleRow() throws {
        let date = Date(timeIntervalSince1970: 0)
        let transfer = AccountTransfer(
            id: TransferID(),
            amount: 20000,
            currency: "EUR",
            date: try #require(Day(string: "2026-11-07")),
            fromAccountID: AccountID(),
            toAccountID: AccountID(),
            note: "risparmi",
            createdAt: date,
            updatedAt: date
        )
        let rows = try lines(CSVDocument.data(forMovements: [
            .transfer(TransferListItem(transfer: transfer, fromAccountName: "Conto principale", toAccountName: "Risparmi")),
            .operation(makeItem(kind: .expense, amount: 500)),
        ]))
        #expect(rows.count == 3)
        #expect(rows[1] == "2026-11-07;Trasferimento;200,00;EUR;;Conto principale → Risparmi;risparmi")
        #expect(rows[2] == "2026-10-30;Uscita;5,00;EUR;Spesa;Conto principale;")
    }

    @Test func reportHasSummaryThenMovements() throws {
        let groceries = try makeItem(kind: .expense, amount: 3_000, category: "Spesa")
        let salary = try makeItem(kind: .income, amount: 10_000, category: "Stipendio")
        let totals = [
            CategoryTotal(category: groceries.category, kind: .expense, amount: 3_000, count: 2),
            CategoryTotal(category: nil, kind: .expense, amount: 1_000, count: 1),
            CategoryTotal(category: salary.category, kind: .income, amount: 10_000, count: 1),
        ]
        let data = CSVDocument.report(
            period: .month(try #require(YearMonth(year: 2026, month: 10))),
            currency: "EUR",
            totals: totals,
            movements: [.operation(salary), .operation(groceries)]
        )
        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])

        let text = try #require(String(data: data.dropFirst(3), encoding: .utf8))
        #expect(text.components(separatedBy: "\r\n") == [
            "Report Home Finances;Ottobre 2026",
            "Dal;2026-10-01",
            "Al;2026-10-31",
            "Valuta;EUR",
            "",
            "Uscite per categoria",
            "categoria;movimenti;importo;quota %",
            "Spesa;2;30,00;75",
            "Acquisti di asset;1;10,00;25",
            "Totale uscite;3;40,00;100",
            "",
            "Entrate per categoria",
            "categoria;movimenti;importo;quota %",
            "Stipendio;1;100,00;100",
            "Totale entrate;1;100,00;100",
            "",
            "Saldo;;60,00",
            "",
            "Movimenti",
            CSVDocument.header,
            "2026-10-30;Entrata;100,00;EUR;Stipendio;Conto principale;",
            "2026-10-30;Uscita;30,00;EUR;Spesa;Conto principale;",
            "",
        ])
    }

    /// Investimenti esclusi (MIGLIORIE-GRAFICHE S4): fuori dalle categorie e dai totali, dentro il saldo.
    @Test func reportCanExcludeInvestments() throws {
        let groceries = try makeItem(kind: .expense, amount: 3_000, category: "Spesa")
        let totals = [
            CategoryTotal(category: groceries.category, kind: .expense, amount: 3_000, count: 2),
            CategoryTotal(category: nil, kind: .expense, amount: 1_000, count: 1),
            CategoryTotal(category: nil, kind: .income, amount: 500, count: 1),
        ]
        let rows = try lines(CSVDocument.report(
            period: .month(try #require(YearMonth(year: 2026, month: 10))),
            currency: "EUR",
            totals: totals,
            movements: [],
            includesInvestments: false
        ))
        #expect(rows.contains("Spesa;2;30,00;100"))
        #expect(rows.contains("Totale uscite;2;30,00;100"))
        #expect(rows.contains("Acquisti di asset (esclusi);1;10,00;"))
        #expect(rows.contains("Totale entrate;0;0,00;"))
        #expect(rows.contains("Vendite di asset (esclusi);1;5,00;"))
        #expect(rows.contains("Saldo;;-35,00"))
    }

    @Test func reportOfAYearAndNegativeBalance() throws {
        let data = CSVDocument.report(
            period: .year(2025),
            currency: "EUR",
            totals: [CategoryTotal(category: nil, kind: .expense, amount: 250, count: 1)],
            movements: []
        )
        let rows = try lines(data)
        #expect(Array(rows.prefix(3)) == ["Report Home Finances;2025", "Dal;2025-01-01", "Al;2025-12-31"])
        #expect(rows.contains("Totale entrate;0;0,00;"))
        #expect(rows.contains("Saldo;;-2,50"))
    }

    @Test func percentagesRoundToOneDecimal() {
        #expect(CSVDocument.percentText(1, of: 3) == "33,3")
        #expect(CSVDocument.percentText(2, of: 3) == "66,7")
        #expect(CSVDocument.percentText(5, of: 0) == "")
    }

    @Test func quotesFieldsWithSeparators() {
        #expect(CSVDocument.escaped("a;b") == "\"a;b\"")
        #expect(CSVDocument.escaped("dice \"ciao\"") == "\"dice \"\"ciao\"\"\"")
        #expect(CSVDocument.escaped("riga\nnuova") == "\"riga\nnuova\"")
        #expect(CSVDocument.escaped("normale") == "normale")
    }

    /// Una nota in un file importato non deve diventare una formula eseguita da Excel.
    @Test(arguments: ["=1+1", "+39 333", "-5", "@SOMMA(A1)", "=HYPERLINK(\"http://x\")"])
    func neutralizesFormulas(text: String) {
        let escaped = CSVDocument.escaped(text)
        let unquoted = escaped.hasPrefix("\"") ? String(escaped.dropFirst()) : escaped
        #expect(unquoted.hasPrefix("'"))
    }
}

struct ImportPreviewTests {
    func summary(id: String = "A", modified: TimeInterval?) -> DatabaseSummary {
        DatabaseSummary(
            databaseID: id,
            lastModifiedAt: modified.map { Date(timeIntervalSince1970: $0) },
            lastModifiedBy: nil,
            movementCount: 0,
            latestMovementDate: nil
        )
    }

    func preview(current: DatabaseSummary, incoming: DatabaseSummary) -> ImportPreview {
        ImportPreview(fileURL: URL(filePath: "/tmp/x"), current: current, incoming: incoming)
    }

    @Test func warnsWhenCurrentDataIsNewer() {
        #expect(preview(current: summary(modified: 200), incoming: summary(modified: 100)).currentIsNewer)
        #expect(!preview(current: summary(modified: 100), incoming: summary(modified: 200)).currentIsNewer)
        #expect(!preview(current: summary(modified: 100), incoming: summary(modified: 100)).currentIsNewer)
        #expect(preview(current: summary(modified: 100), incoming: summary(modified: nil)).currentIsNewer)
        #expect(!preview(current: summary(modified: nil), incoming: summary(modified: 100)).currentIsNewer)
    }

    @Test func detectsDifferentDatabase() {
        #expect(preview(current: summary(id: "A", modified: nil), incoming: summary(id: "B", modified: nil)).isDifferentDatabase)
        #expect(!preview(current: summary(id: "A", modified: nil), incoming: summary(id: "A", modified: nil)).isDifferentDatabase)
    }
}
