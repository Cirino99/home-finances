import Core
import Foundation
import Testing
@testable import Persistence

struct MovementRepositoryTests {
    // MARK: Elenco

    @Test func mixesOperationsAndTransfersInOrder() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount()
        let older = try await fixture.addOperation(.expense, amount: 100, on: "2026-11-06")
        fixture.clock.advance(by: 1)
        let sameDayFirst = try await fixture.addOperation(.income, amount: 200, on: "2026-11-07")
        fixture.clock.advance(by: 1)
        let sameDayLater = try await fixture.addTransfer(amount: 300, on: "2026-11-07", from: fixture.account, to: savings)

        let ids = try await fixture.movements().map(\.id)
        #expect(ids == [.transfer(sameDayLater.id), .operation(sameDayFirst.id), .operation(older.id)])
    }

    @Test func pagesHaveNoGapsOrDuplicates() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount()
        var expected: Set<MovementID> = []
        for day in 1...5 {
            let operation = try await fixture.addOperation(.expense, amount: 100, on: String(format: "2026-10-%02d", day))
            let transfer = try await fixture.addTransfer(
                amount: 100, on: String(format: "2026-10-%02d", day), from: fixture.account, to: savings
            )
            expected.formUnion([.operation(operation.id), .transfer(transfer.id)])
        }

        var seen: [MovementID] = []
        for offset in stride(from: 0, to: 10, by: 3) {
            seen += try await fixture.movements(MovementQuery(limit: 3, offset: offset)).map(\.id)
        }
        #expect(seen.count == 10)
        #expect(Set(seen) == expected)
        #expect(try await fixture.movements(MovementQuery(limit: 10)).map(\.id) == seen)
    }

    @Test func filtersByKind() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount()
        let income = try await fixture.addOperation(.income, amount: 100, on: "2026-11-01")
        let expense = try await fixture.addOperation(.expense, amount: 100, on: "2026-11-02")
        let transfer = try await fixture.addTransfer(amount: 100, on: "2026-11-03", from: fixture.account, to: savings)

        #expect(try await fixture.movements(MovementQuery(kind: .income)).map(\.id) == [.operation(income.id)])
        #expect(try await fixture.movements(MovementQuery(kind: .expense)).map(\.id) == [.operation(expense.id)])
        #expect(try await fixture.movements(MovementQuery(kind: .transfer)).map(\.id) == [.transfer(transfer.id)])
        #expect(try await fixture.movements().count == 3)
    }

    @Test func categoryExcludesTransfers() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount()
        let expense = try await fixture.addOperation(.expense, amount: 100, on: "2026-11-02")
        try await fixture.addTransfer(amount: 100, on: "2026-11-03", from: fixture.account, to: savings)

        let ids = try await fixture.movements(MovementQuery(categoryID: fixture.expenseCategory.id)).map(\.id)
        #expect(ids == [.operation(expense.id)])
    }

    @Test func accountFilterIncludesBothDirections() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount("Risparmi")
        let cash = try await fixture.addAccount("Contanti")
        let onSavings = try await fixture.addOperation(.expense, amount: 100, on: "2026-11-01", account: savings)
        try await fixture.addOperation(.expense, amount: 100, on: "2026-11-02")
        let incoming = try await fixture.addTransfer(amount: 500, on: "2026-11-03", from: fixture.account, to: savings)
        let outgoing = try await fixture.addTransfer(amount: 200, on: "2026-11-04", from: savings, to: cash)
        try await fixture.addTransfer(amount: 50, on: "2026-11-05", from: fixture.account, to: cash)

        let items = try await fixture.movements(MovementQuery(accountID: savings.id))
        #expect(items.map(\.id) == [.transfer(outgoing.id), .transfer(incoming.id), .operation(onSavings.id)])
        #expect(items.map { $0.signedAmount(for: savings.id) } == [-200, 500, -100])
    }

    @Test func searchesNotesCategoriesAndAccountNames() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount("Libretto postale")
        let byNote = try await fixture.addOperation(.expense, amount: 100, on: "2026-11-01", note: "regalo postale")
        let byAccount = try await fixture.addTransfer(amount: 100, on: "2026-11-02", from: fixture.account, to: savings)
        let byTransferNote = try await fixture.addTransfer(
            amount: 100, on: "2026-11-03", from: savings, to: fixture.account, note: "Rientro 100%"
        )

        let postal = try await fixture.movements(MovementQuery(searchText: "postale")).map(\.id)
        #expect(Set(postal) == [.operation(byNote.id), .transfer(byAccount.id), .transfer(byTransferNote.id)])

        // `%` è un carattere normale, non un jolly.
        let percent = try await fixture.movements(MovementQuery(searchText: "100%")).map(\.id)
        #expect(percent == [.transfer(byTransferNote.id)])

        let category = try await fixture.movements(MovementQuery(searchText: fixture.expenseCategory.name)).map(\.id)
        #expect(category == [.operation(byNote.id)])
    }

    /// Il campo dice "Nota, categoria o conto": il nome del conto trova anche le sue operazioni.
    @Test func searchFindsOperationsByAccountName() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount("Libretto")
        let onSavings = try await fixture.addOperation(.expense, amount: 100, on: "2026-11-01", account: savings)
        try await fixture.addOperation(.expense, amount: 100, on: "2026-11-02")
        let moved = try await fixture.addTransfer(amount: 100, on: "2026-11-03", from: fixture.account, to: savings)

        let ids = try await fixture.movements(MovementQuery(searchText: "libretto")).map(\.id)
        #expect(ids == [.transfer(moved.id), .operation(onSavings.id)])
    }

    @Test func filtersByMonth() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount()
        try await fixture.addOperation(.expense, amount: 100, on: "2026-10-31")
        let inMonth = try await fixture.addTransfer(amount: 100, on: "2026-11-01", from: fixture.account, to: savings)
        try await fixture.addTransfer(amount: 100, on: "2026-12-01", from: fixture.account, to: savings)

        let month = try #require(YearMonth(year: 2026, month: 11))
        #expect(try await fixture.movements(MovementQuery(period: .month(month))).map(\.id) == [.transfer(inMonth.id)])
    }

    @Test func updatesAfterWrites() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount()
        var iterator = fixture.database.movements.observeMovements(MovementQuery()).makeAsyncIterator()
        #expect(try await iterator.next()?.isEmpty == true)

        try await fixture.addTransfer(amount: 100, on: "2026-11-01", from: fixture.account, to: savings)
        #expect(try await iterator.next()?.count == 1)
    }

    // MARK: Totali e saldi

    /// Spostare soldi tra i propri conti non è guadagnare né spendere (§ 6.4).
    @Test func transfersDoNotChangeIncomeAndExpenseTotals() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount()
        try await fixture.addOperation(.income, amount: 1000, on: "2026-11-01")
        try await fixture.addOperation(.expense, amount: 300, on: "2026-11-02")
        let month = try #require(YearMonth(year: 2026, month: 11))
        let operations = fixture.database.operations

        let monthBefore = try await operations.observeTotals(for: month).firstValue()
        let monthsBefore = try await operations.observeMonthlyTotals(year: nil).firstValue()
        let yearsBefore = try await operations.observeYearlyTotals().firstValue()

        try await fixture.addTransfer(amount: 500, on: "2026-11-03", from: fixture.account, to: savings)
        try await fixture.addTransfer(amount: 500, on: "2025-06-03", from: savings, to: fixture.account)

        #expect(try await operations.observeTotals(for: month).firstValue() == monthBefore)
        #expect(try await operations.observeMonthlyTotals(year: nil).firstValue() == monthsBefore)
        #expect(try await operations.observeYearlyTotals().firstValue() == yearsBefore)
        #expect(monthBefore == PeriodTotals(income: 1000, expense: 300))
    }

    @Test func balancesCombineAllMovements() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount("Risparmi", initialBalance: 10000)
        try await fixture.addOperation(.income, amount: 5000, on: "2026-11-01")
        try await fixture.addOperation(.expense, amount: 1500, on: "2026-11-02")
        try await fixture.addOperation(.expense, amount: 700, on: "2026-11-03", account: savings)
        try await fixture.addTransfer(amount: 2000, on: "2026-11-04", from: fixture.account, to: savings)
        // Anche una data futura conta (§ 6.4).
        try await fixture.addTransfer(amount: 300, on: "2030-01-01", from: savings, to: fixture.account)

        let balances = try await fixture.balances()
        #expect(balances.map(\.account.id) == [fixture.account.id, savings.id])
        #expect(balances[0].balance == 5000 - 1500 - 2000 + 300)
        #expect(balances[1].balance == 10000 - 700 + 2000 - 300)
        #expect(AccountBalance.total(of: balances) == 10000 + 5000 - 1500 - 700)
    }

    @Test func balancesIncludeArchivedAccounts() async throws {
        let fixture = try await Fixture()
        let old = try await fixture.addAccount("Vecchio", initialBalance: 400)
        try await fixture.database.accounts.setArchived(old.id, isArchived: true)

        let balances = try await fixture.balances()
        let archived = try #require(balances.first { $0.account.id == old.id })
        #expect(archived.account.isArchived)
        #expect(archived.balance == 400)
        #expect(AccountBalance.total(of: balances) == 400)
    }
}

/// La liquidità di un conto movimento per movimento (MIGLIORIE-GRAFICHE M5).
extension MovementRepositoryTests {
    @Test func balanceHistoryAddsMovementsInOrder() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount(initialBalance: 1_000)
        let salary = try await fixture.addOperation(.income, amount: 500, on: "2026-11-01", account: savings)
        fixture.clock.advance(by: 1)
        let rent = try await fixture.addOperation(.expense, amount: 300, on: "2026-11-02", account: savings)
        fixture.clock.advance(by: 1)
        let out = try await fixture.addTransfer(amount: 100, on: "2026-11-03", from: savings, to: fixture.account)
        // Un movimento di un altro conto non conta.
        try await fixture.addOperation(.expense, amount: 999, on: "2026-11-04")

        let history = try #require(try await fixture.database.movements.observeBalanceHistory(account: savings.id).firstValue() ?? nil)
        #expect(history.initialBalance == 1_000)
        #expect(history.steps.map(\.movement) == [.operation(salary.id), .operation(rent.id), .transfer(out.id)])
        #expect(history.steps.map(\.balance) == [1_500, 1_200, 1_100])
        #expect(history.balance(after: .operation(rent.id)) == 1_200)
    }

    @Test func balanceHistoryOfAMissingAccountIsNil() async throws {
        let fixture = try await Fixture()
        let value = try await fixture.database.movements.observeBalanceHistory(account: AccountID()).firstValue()
        #expect(value == .some(nil))
    }
}

/// Liquidità e asset di tutti i conti, o di uno, a fine mese (MIGLIORIE-GRAFICHE C2).
extension MovementRepositoryTests {
    @Test func netWorthHistoryValuesAssetsWithTheirPrices() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 1_000)
        // 2 quote per 2,00 €, poi 1,50 € a quota il 10 novembre.
        let asset = try await fixture.database.assets.createAsset(
            AssetDraft(name: "ETF", symbol: "ETF", kind: .etf),
            in: broker.id,
            firstTrade: AssetTradeDraft(
                kind: .buy, quantity: 2 * AssetUnits.perUnit, amount: 200, date: try #require(Day(string: "2026-11-02"))
            )
        )
        try await fixture.database.instruments.setPrice(
            asset.instrumentID, price: 150_000_000, date: try #require(Day(string: "2026-11-10"))
        )
        try await fixture.addOperation(.expense, amount: 50, on: "2026-11-03")
        // Un trasferimento tra conti non cambia il totale.
        try await fixture.addTransfer(amount: 100, on: "2026-11-04", from: broker, to: fixture.account)
        let november = try #require(YearMonth(year: 2026, month: 11))

        let all = try #require(try await fixture.database.movements.observeBalanceHistory(account: nil).firstValue() ?? nil)
        let total = try #require(all.monthEndNetWorth(count: 1, through: november).first)
        #expect(total.liquidity == 1_000 - 200 - 50)
        #expect(total.investments == 300)
        #expect(total.costValuedAssets == 0)

        let account = try #require(try await fixture.database.movements.observeBalanceHistory(account: broker.id).firstValue() ?? nil)
        let point = try #require(account.monthEndNetWorth(count: 1, through: november).first)
        #expect(point.liquidity == 1_000 - 200 - 100)
        #expect(point.investments == 300)

        // Il conto senza asset non ne conta.
        let main = try #require(try await fixture.database.movements.observeBalanceHistory(account: fixture.account.id).firstValue() ?? nil)
        #expect(main.monthEndNetWorth(count: 1, through: november).first?.investments == 0)
    }
}

/// Totale netto di ogni giorno e mesi con movimenti, per lo Storico (MIGLIORIE-GRAFICHE G4).
extension MovementRepositoryTests {
    @Test func dayTotalsFollowTheFilters() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount(initialBalance: 1_000)
        try await fixture.addOperation(.income, amount: 500, on: "2026-11-01")
        try await fixture.addOperation(.expense, amount: 120, on: "2026-11-01")
        try await fixture.addOperation(.expense, amount: 30, on: "2026-11-02", account: savings)
        try await fixture.addTransfer(amount: 200, on: "2026-11-02", from: savings, to: fixture.account)
        _ = try await fixture.database.assets.createAsset(
            AssetDraft(name: "ETF", symbol: "ETF", kind: .etf),
            in: savings.id,
            firstTrade: AssetTradeDraft(
                kind: .buy, quantity: AssetUnits.perUnit, amount: 100, date: try #require(Day(string: "2026-11-02"))
            )
        )
        let first = try #require(Day(string: "2026-11-01"))
        let second = try #require(Day(string: "2026-11-02"))
        let movements = fixture.database.movements

        // Tutti i conti: i trasferimenti non contano, gli acquisti sì.
        let all = try #require(try await movements.observeDayTotals(MovementQuery()).firstValue())
        #expect(all[first] == 380)
        // Valori attesi con un tipo esplicito: dentro `#expect` un'espressione confrontata con un opzionale non
        // viene letta come `Int64`.
        let allSecond: Int64 = -30 - 100
        #expect(all[second] == allSecond)

        // Un conto: il trasferimento conta con il segno visto dal conto.
        let account = try #require(try await movements.observeDayTotals(MovementQuery(accountID: savings.id)).firstValue())
        let accountSecond: Int64 = -30 - 200 - 100
        #expect(account[second] == accountSecond)
        #expect(account[first] == nil)

        // Gli stessi filtri dell'elenco, senza pagine.
        let expenses = try #require(
            try await movements.observeDayTotals(MovementQuery(kind: .expense, limit: 1)).firstValue()
        )
        #expect(expenses[first] == -120)
        #expect(expenses[second] == -30)
    }

    @Test func movementMonthsComeFromEveryKindOfMovement() async throws {
        let fixture = try await Fixture()
        let savings = try await fixture.addAccount(initialBalance: 1_000)
        try await fixture.addOperation(.expense, amount: 10, on: "2026-11-05")
        try await fixture.addTransfer(amount: 10, on: "2025-03-02", from: savings, to: fixture.account)

        let months = try #require(try await fixture.database.movements.observeMovementMonths().firstValue())
        #expect(months == [YearMonth(year: 2026, month: 11), YearMonth(year: 2025, month: 3)].compactMap(\.self))
    }
}

/// Solo acquisti o solo vendite di asset, da "Acquisti di asset" e "Vendite di asset" nelle Statistiche (§ 8.10).
extension MovementRepositoryTests {
    @Test func assetTradeKindKeepsOnlyThoseTrades() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 1_000)
        try await fixture.addOperation(.expense, amount: 50, on: "2026-11-03")
        try await fixture.addTransfer(amount: 100, on: "2026-11-04", from: broker, to: fixture.account)
        let asset = try await fixture.database.assets.createAsset(
            AssetDraft(name: "ETF", symbol: "ETF", kind: .etf),
            in: broker.id,
            firstTrade: AssetTradeDraft(
                kind: .buy, quantity: 2 * AssetUnits.perUnit, amount: 200, date: try #require(Day(string: "2026-11-02"))
            )
        )
        _ = try await fixture.database.assets.createTrade(
            AssetTradeDraft(kind: .sell, quantity: AssetUnits.perUnit, amount: 120, date: try #require(Day(string: "2026-11-05"))),
            for: asset.id
        )
        let november = StatisticsPeriod.month(try #require(YearMonth(year: 2026, month: 11)))
        let movements = fixture.database.movements

        let buys = try #require(try await movements.observeMovements(MovementQuery(period: november, assetTradeKind: .buy)).firstValue())
        #expect(buys.count == 1)
        #expect(buys.first?.signedAmount(for: nil) == -200)

        let sells = try #require(try await movements.observeMovements(MovementQuery(period: november, assetTradeKind: .sell)).firstValue())
        #expect(sells.count == 1)
        #expect(sells.first?.signedAmount(for: nil) == 120)

        // Il totale del giorno segue lo stesso filtro.
        let totals = try #require(try await movements.observeDayTotals(MovementQuery(assetTradeKind: .buy)).firstValue())
        let expectedTotal: Int64 = -200
        #expect(totals.values.reduce(0, +) == expectedTotal)
    }
}
