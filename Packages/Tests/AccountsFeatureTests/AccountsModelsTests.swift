import Core
import Foundation
import Persistence
import Testing
@testable import AccountsFeature

@MainActor
struct AccountsModelsTests {
    let database: AppDatabase
    let main: Account
    let expense: OperationCategory

    init() async throws {
        database = try AppDatabase.inMemory()
        try await database.seedIfNeeded(currency: "EUR")
        main = try #require(try await Self.first(database.accounts.observeAccounts(includingArchived: false)).first)
        let categories = try await Self.first(database.categories.observeCategories(includingArchived: false))
        expense = try #require(categories.first { $0.kind == .expense })
    }

    static func first<Value: Sendable>(_ stream: AsyncThrowingStream<Value, any Error>) async throws -> Value {
        for try await value in stream {
            return value
        }
        throw CancellationError()
    }

    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Condizione non raggiunta in tempo")
    }

    func addAccount(_ name: String, initialBalance: Int64 = 0) async throws -> Account {
        try await database.accounts.create(name: name, currency: "EUR", initialBalance: initialBalance)
    }

    @discardableResult
    func spend(_ amount: Int64, on date: String, from account: Account) async throws -> FinanceOperation {
        try await database.operations.create(OperationDraft(
            kind: .expense,
            amount: amount,
            date: try #require(Day(string: date)),
            accountID: account.id,
            categoryID: expense.id
        ))
    }

    @discardableResult
    func transfer(_ amount: Int64, on date: String, from: Account, to: Account) async throws -> AccountTransfer {
        try await database.transfers.create(TransferDraft(
            amount: amount,
            date: try #require(Day(string: date)),
            fromAccountID: from.id,
            toAccountID: to.id
        ))
    }

    // MARK: Elenco dei conti

    @Test func singleAccountCannotTransfer() async throws {
        let model = AccountsModel(movements: database.movements)
        let task = Task { await model.observeBalances() }
        defer { task.cancel() }
        try await waitUntil { model.hasLoaded }

        #expect(model.activeBalances.map(\.account.id) == [main.id])
        #expect(model.total == 0)
        #expect(model.currency == "EUR")
        #expect(!model.canTransfer)
    }

    @Test func totalAndBalancesFollowMovements() async throws {
        let savings = try await addAccount("Risparmi", initialBalance: 100_000)
        let model = AccountsModel(movements: database.movements)
        let task = Task { await model.observeBalances() }
        defer { task.cancel() }
        try await waitUntil { model.activeBalances.count == 2 }
        #expect(model.canTransfer)
        #expect(model.total == 100_000)

        try await transfer(30_000, on: "2026-11-01", from: savings, to: main)
        try await spend(5_000, on: "2026-11-02", from: main)

        try await waitUntil { model.total == 95_000 }
        #expect(model.activeBalances.map(\.balance) == [25_000, 70_000])
    }

    @Test func archivedAccountsWithBalanceAreListedAndCounted() async throws {
        let empty = try await addAccount("Vuoto")
        let old = try await addAccount("Vecchio", initialBalance: 4_000)
        try await database.accounts.setArchived(empty.id, isArchived: true)
        try await database.accounts.setArchived(old.id, isArchived: true)

        let model = AccountsModel(movements: database.movements)
        let task = Task { await model.observeBalances() }
        defer { task.cancel() }
        try await waitUntil { model.hasLoaded }

        #expect(model.activeBalances.map(\.account.id) == [main.id])
        #expect(model.archivedBalances.map(\.account.id) == [old.id], "Un conto archiviato vuoto non si mostra")
        #expect(model.total == 4_000, "I soldi di un conto archiviato ci sono ancora")
        #expect(!model.canTransfer, "Contano solo i conti attivi")
    }

    // MARK: Dettaglio del conto

    @Test func detailShowsTheBalanceOfTheAccount() async throws {
        let savings = try await addAccount("Risparmi", initialBalance: 50_000)
        for day in 1...4 {
            try await spend(100, on: String(format: "2026-11-%02d", day), from: savings)
        }
        try await spend(999, on: "2026-11-05", from: main)
        try await transfer(1_000, on: "2026-11-06", from: savings, to: main)
        try await transfer(2_000, on: "2026-11-07", from: main, to: savings)

        let model = AccountDetailModel(accountID: savings.id, movements: database.movements)
        let balanceTask = Task { await model.observeBalance() }
        defer { balanceTask.cancel() }
        try await waitUntil { model.hasLoadedBalance }

        // Valore atteso con un tipo esplicito: dentro `#expect`, un'espressione aritmetica confrontata
        // con un opzionale non viene letta come `Int64`, e il confronto fallisce anche a valori uguali.
        let expectedBalance: Int64 = 50_000 - 400 - 1_000 + 2_000
        #expect(model.balance?.balance == expectedBalance)
        #expect(model.showsTransferButton)
        #expect(model.canTransfer)
    }

    @Test func archivedAccountHasNoTransferButton() async throws {
        let old = try await addAccount("Vecchio", initialBalance: 1_000)
        try await database.accounts.setArchived(old.id, isArchived: true)

        let model = AccountDetailModel(accountID: old.id, movements: database.movements)
        let task = Task { await model.observeBalance() }
        defer { task.cancel() }
        try await waitUntil { model.hasLoadedBalance }

        #expect(model.balance?.balance == 1_000)
        #expect(!model.showsTransferButton)
    }

    @Test func missingAccountIsReported() async throws {
        let model = AccountDetailModel(accountID: AccountID(), movements: database.movements)
        let task = Task { await model.observeBalance() }
        defer { task.cancel() }
        try await waitUntil { model.hasLoadedBalance }

        #expect(model.isMissing)
        #expect(!model.showsTransferButton)
    }

    // MARK: Asset (§ 8.7, § 8.9)

    @discardableResult
    func addAsset(
        _ name: String,
        to account: Account,
        _ kind: AssetTradeKind,
        quantity: Int64,
        amount: Int64,
        on date: String = "2026-12-01"
    ) async throws -> Asset {
        try await database.assets.createAsset(
            AssetDraft(name: name, symbol: name.uppercased(), kind: .etf),
            in: account.id,
            firstTrade: AssetTradeDraft(
                kind: kind, quantity: quantity * AssetUnits.perUnit, amount: amount, date: try #require(Day(string: date))
            )
        )
    }

    @Test func withoutAssetsTheCardShowsTheTotalBalance() async throws {
        let model = AccountsModel(movements: database.movements)
        let task = Task { await model.observeBalances() }
        defer { task.cancel() }
        try await waitUntil { model.hasLoaded }
        #expect(!model.hasAssets)
        #expect(model.netWorth == model.total)
    }

    @Test func netWorthAddsAssetsToLiquidity() async throws {
        let broker = try await addAccount("Broker", initialBalance: 100_000)
        try await addAsset("ETF", to: broker, .buy, quantity: 10, amount: 30_000)
        try await addAsset("Oro", to: broker, .opening, quantity: 1, amount: 50_000)

        let model = AccountsModel(movements: database.movements)
        let task = Task { await model.observeBalances() }
        defer { task.cancel() }
        try await waitUntil { model.hasAssets }

        #expect(model.total == 70_000, "L'acquisto esce dalla liquidità, il carico no")
        #expect(model.totalAssets == 80_000)
        #expect(model.netWorth == 150_000)
    }

    @Test func archivedAccountWithOnlyAssetsIsListed() async throws {
        let old = try await addAccount("Vecchio broker")
        try await addAsset("Oro", to: old, .opening, quantity: 1, amount: 5_000)
        try await database.accounts.setArchived(old.id, isArchived: true)

        let model = AccountsModel(movements: database.movements)
        let task = Task { await model.observeBalances() }
        defer { task.cancel() }
        try await waitUntil { model.hasLoaded }
        #expect(model.archivedBalances.map(\.account.id) == [old.id], "Liquidità zero, ma ha asset")
    }

    @Test func detailSplitsOpenAndClosedAssets() async throws {
        let broker = try await addAccount("Broker", initialBalance: 100_000)
        let open = try await addAsset("Aperto", to: broker, .buy, quantity: 2, amount: 2_000)
        let sold = try await addAsset("Venduto", to: broker, .buy, quantity: 1, amount: 1_000)
        try await database.assets.createTrade(
            AssetTradeDraft(kind: .sell, quantity: AssetUnits.perUnit, amount: 1_200, date: try #require(Day(string: "2026-12-02"))),
            for: sold.id
        )
        let archived = try await addAsset("Archiviato", to: broker, .opening, quantity: 1, amount: 500)
        try await database.assets.setArchived(archived.id, isArchived: true)

        let model = AccountDetailModel(accountID: broker.id, movements: database.movements, assets: database.assets)
        let balanceTask = Task { await model.observeBalance() }
        let holdingsTask = Task { await model.observeHoldings() }
        defer {
            balanceTask.cancel()
            holdingsTask.cancel()
        }
        try await waitUntil { model.hasLoadedBalance && model.hasLoadedHoldings }

        #expect(model.openHoldings.map(\.asset.id) == [open.id])
        #expect(Set(model.closedHoldings.map(\.asset.id)) == [sold.id, archived.id])
        #expect(model.showsAssetActions)
        #expect(model.balance?.openAssetCount == 2, "Anche l'archiviato posseduto conta")
    }

    @Test func assetDetailFollowsTradesAndArchiving() async throws {
        let broker = try await addAccount("Broker", initialBalance: 100_000)
        let asset = try await addAsset("ETF", to: broker, .buy, quantity: 10, amount: 10_000)

        let model = AssetDetailModel(assetID: asset.id, assets: database.assets)
        let holdingTask = Task { await model.observeHolding() }
        let tradesTask = Task { await model.observeTrades() }
        defer {
            holdingTask.cancel()
            tradesTask.cancel()
        }
        try await waitUntil { model.hasLoaded && model.trades.count == 1 }
        #expect(model.canBuy)
        #expect(model.canSell)
        #expect(!model.hasSales)
        #expect(model.archivingNeedsConfirmation)

        try await database.assets.createTrade(
            AssetTradeDraft(kind: .sell, quantity: 10 * AssetUnits.perUnit, amount: 12_000, date: try #require(Day(string: "2026-12-02"))),
            for: asset.id
        )
        try await waitUntil { model.trades.count == 2 }
        try await waitUntil { model.holding?.position.isOpen == false }
        #expect(model.hasSales)
        #expect(!model.canSell)
        #expect(!model.archivingNeedsConfirmation, "Non posseduto: si archivia senza chiedere")
        #expect(model.holding?.position.realizedMinorUnits == 2_000)

        #expect(try await model.remove() == .archived, "Con movimenti non si cancella")
        try await waitUntil { model.holding?.asset.isArchived == true }
        #expect(!model.canBuy)
    }

    @Test func assetDetailListsTradesAndTransfersTogether() async throws {
        let broker = try await addAccount("Broker", initialBalance: 100_000)
        let wallet = try await addAccount("Wallet")
        let asset = try await addAsset("ETF", to: broker, .buy, quantity: 10, amount: 10_000)
        let transfer = try await database.assets.createTransfer(
            AssetTransferDraft(quantity: 4 * AssetUnits.perUnit, date: try #require(Day(string: "2026-12-02"))),
            from: asset.id,
            to: .newAsset(in: wallet.id)
        )

        let model = AssetDetailModel(assetID: asset.id, assets: database.assets)
        let tasks = [
            Task { await model.observeHolding() },
            Task { await model.observeTrades() },
            Task { await model.observeTransfers() },
        ]
        defer { tasks.forEach { $0.cancel() } }
        try await waitUntil { model.hasLoaded && model.entries.count == 2 }

        let buy = try #require(model.trades.first)
        #expect(model.entries.map(\.id) == [.transfer(transfer.id), .trade(buy.id)], "Dal più recente")
        #expect(model.canTransfer)
        #expect(model.holding?.position.quantity == 6 * AssetUnits.perUnit)
    }

    @Test func routesForAssets() {
        let router = AppRouter()
        let account = AccountID()
        let asset = AssetID()
        router.newTrade(.sell, account: account, asset: asset)
        #expect(router.editor == .newTrade(kind: .sell, account: account, asset: asset))
        router.accountsPath = [.account(account), .asset(asset), .assetTrade(AssetTradeID())]
        router.resetNavigation()
        #expect(router.accountsPath.isEmpty)
        #expect(router.editor == nil)
    }

    // MARK: Router

    @Test func lockAndImportCloseAccountManagementAndPath() {
        let router = AppRouter()
        router.accountsPath = [.account(main.id)]
        router.isAccountManagementPresented = true

        router.dismissPresentations()
        #expect(!router.isAccountManagementPresented)
        #expect(router.accountsPath == [.account(main.id)], "Dopo lo sblocco si ritrova la stessa posizione")

        router.resetNavigation()
        #expect(router.accountsPath.isEmpty)
    }
}

/// Movimenti del conto dentro Conti (MIGLIORIE-GRAFICHE C1).
extension AccountsModelsTests {
    func loaded(_ model: AccountMovementsModel, expecting count: Int) async throws -> Task<Void, Never> {
        let task = Task { await model.observe() }
        try await waitUntil { model.hasLoaded && model.items.count == count }
        return task
    }

    @Test func accountMovementsAreOnlyTheAccountsAndGroupedByMonth() async throws {
        let savings = try await addAccount("Risparmi", initialBalance: 50_000)
        try await spend(100, on: "2026-10-20", from: savings)
        try await spend(200, on: "2026-11-02", from: savings)
        try await spend(999, on: "2026-11-03", from: main)
        try await transfer(300, on: "2026-11-04", from: savings, to: main)

        let model = AccountMovementsModel(accountID: savings.id, movements: database.movements)
        let task = try await loaded(model, expecting: 3)
        defer { task.cancel() }

        #expect(model.sections.map(\.key) == [try #require(YearMonth(year: 2026, month: 11)), try #require(YearMonth(year: 2026, month: 10))])
        #expect(model.sections.map(\.items.count) == [2, 1])
        #expect(model.items.map { $0.signedAmount(for: savings.id) } == [-300, -200, -100])
    }

    @Test func accountMovementsFilters() async throws {
        let savings = try await addAccount("Risparmi", initialBalance: 50_000)
        try await spend(100, on: "2026-11-02", from: savings)
        try await transfer(300, on: "2026-11-04", from: savings, to: main)
        try await transfer(50, on: "2026-11-05", from: main, to: savings)

        let model = AccountMovementsModel(accountID: savings.id, filter: .transfers, movements: database.movements)
        #expect(model.query.kind == .transfer)
        #expect(model.query.accountID == savings.id)
        let task = try await loaded(model, expecting: 2)
        defer { task.cancel() }
        #expect(model.items.map { $0.signedAmount(for: savings.id) } == [50, -300])

        model.filter = .expense
        #expect(model.query.kind == .expense)
        model.filter = .all
        #expect(model.query.kind == nil)
        #expect(AccountMovementsModel.Filter(.transfer) == .transfers)
        #expect(AccountMovementsModel.Filter(nil) == .all)
    }

    @Test func detailShowsTheLastTenAndPagesInShowAll() async throws {
        let savings = try await addAccount("Risparmi", initialBalance: 50_000)
        for day in 1...12 {
            try await spend(10, on: String(format: "2026-11-%02d", day), from: savings)
        }

        let detail = AccountMovementsModel(
            accountID: savings.id, movements: database.movements, pageSize: AccountMovementsModel.detailLimit
        )
        let task = try await loaded(detail, expecting: AccountMovementsModel.detailLimit)
        defer { task.cancel() }
        #expect(detail.hasMore, "\"Mostra tutti\" compare se ce ne sono altri")

        let all = AccountMovementsModel(accountID: savings.id, movements: database.movements)
        let allTask = try await loaded(all, expecting: 12)
        defer { allTask.cancel() }
        #expect(!all.hasMore)
    }

    @Test func transferTitlesAreSeenFromTheAccount() async throws {
        let savings = try await addAccount("Risparmi", initialBalance: 50_000)
        try await transfer(300, on: "2026-11-04", from: main, to: savings)

        let model = AccountMovementsModel(accountID: main.id, movements: database.movements)
        let task = try await loaded(model, expecting: 1)
        defer { task.cancel() }
        guard case .transfer(let item) = try #require(model.items.first) else {
            Issue.record("Atteso un trasferimento")
            return
        }
        #expect(item.title(for: main.id) == "Verso Risparmi")
        #expect(item.title(for: savings.id) == "Da \(main.name)")
        #expect(item.title(for: nil) == "\(main.name) → Risparmi")
    }
}

/// Sezione Investimenti nell'elenco dei conti (MIGLIORIE-GRAFICHE C4).
extension AccountsModelsTests {
    @Test func investmentsShowGainAndInstrumentCount() async throws {
        // 10 quote già possedute, pagate 1.000,00 €; poi il prezzo sale a 110,00 €.
        let asset = try await addAsset("ETF", to: main, .opening, quantity: 10, amount: 100_000)
        try await database.instruments.setPrice(
            asset.instrumentID, price: 110 * AssetUnits.perUnit, date: try #require(Day(string: "2026-12-02"))
        )

        let model = AccountsModel(movements: database.movements, instruments: database.instruments)
        let task = Task { await model.observeInstruments() }
        defer { task.cancel() }
        try await waitUntil { model.instrumentCount == 1 && model.investmentGain != 0 }

        #expect(model.investmentGain == 10_000)
        #expect(model.investmentGainFraction == 0.1)
    }

    @Test func withoutInstrumentsThereIsNoGain() async throws {
        let model = AccountsModel(movements: database.movements, instruments: database.instruments)
        #expect(model.instrumentCount == 0)
        #expect(model.investmentGain == 0)
        #expect(model.investmentGainFraction == nil)
    }
}

/// Il pager comune a Storico e Conti, con il filtro per conto (MIGLIORIE-GRAFICHE C1).
extension AccountsModelsTests {
    @Test func pagerFiltersByAccountAndLoadsMorePages() async throws {
        let savings = try await addAccount("Risparmi", initialBalance: 50_000)
        for day in 1...5 {
            try await spend(10, on: String(format: "2026-11-%02d", day), from: savings)
        }
        try await spend(999, on: "2026-11-06", from: main)

        let pager = MovementPager(filter: MovementQuery(accountID: savings.id), movements: database.movements, pageSize: 2)
        #expect(pager.query.limit == 2)
        let first = Task { await pager.observe() }
        try await waitUntil { pager.items.count == 2 }
        first.cancel()
        #expect(pager.hasMore)

        pager.loadMore()
        #expect(pager.query.limit == 4)
        let second = Task { await pager.observe() }
        defer { second.cancel() }
        try await waitUntil { pager.items.count == 4 }
        #expect(pager.items.allSatisfy { $0.signedAmount(for: savings.id) == -10 }, "Solo i movimenti del conto")

        // Un filtro diverso riparte dalla prima pagina; lo stesso filtro no.
        pager.filter = MovementQuery(accountID: savings.id)
        #expect(pager.query.limit == 4)
        pager.filter = MovementQuery(kind: .expense, accountID: savings.id)
        #expect(pager.query.limit == 2)
    }

    @Test func sectionsGroupConsecutiveItems() async throws {
        let savings = try await addAccount("Risparmi", initialBalance: 50_000)
        try await spend(10, on: "2026-11-02", from: savings)
        try await spend(10, on: "2026-11-02", from: savings)
        try await spend(10, on: "2026-10-30", from: savings)

        let pager = MovementPager(filter: MovementQuery(accountID: savings.id), movements: database.movements)
        let task = Task { await pager.observe() }
        defer { task.cancel() }
        try await waitUntil { pager.items.count == 3 }
        #expect(pager.items.sections(by: \.date).map(\.items.count) == [2, 1])
        #expect(pager.items.sections(by: \.date.yearMonth).count == 2)
    }
}

/// L'estratto conto del Mac (MIGLIORIE-GRAFICHE M5).
extension AccountsModelsTests {
    @Test func ledgerHasBalanceAfterEachMovementAndTheMonthSummary() async throws {
        let savings = try await addAccount("Risparmi", initialBalance: 1_000)
        try await spend(100, on: "2026-11-02", from: savings)
        try await transfer(300, on: "2026-12-03", from: main, to: savings)
        let groceries = try await spend(50, on: "2026-12-05", from: savings)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12)))
        let model = AccountLedgerModel(accountID: savings.id, movements: database.movements, now: now, calendar: calendar)
        let tasks = [
            Task { await model.observeItems() },
            Task { await model.observeHistory() },
            Task { await model.observeSummary() },
        ]
        defer { tasks.forEach { $0.cancel() } }
        try await waitUntil { model.items.count == 3 && model.history != nil && model.movementCount == 3 }

        // Valore atteso con un tipo esplicito, come in `detailShowsTheBalanceOfTheAccount`: dentro `#expect`
        // un'espressione aritmetica confrontata con un opzionale non viene letta come `Int64`.
        let expectedBalance: Int64 = 1_000 - 100 + 300 - 50
        #expect(model.balance(after: .operation(groceries.id)) == expectedBalance)
        // Il mese in corso: l'uscita conta, il trasferimento no.
        #expect(model.monthTotals?.expense == 50)
        #expect(model.monthTotals?.income == 0)
        #expect(model.chartPoints.count == AccountLedgerModel.chartMonthCount)
        #expect(model.chartPoints.last?.total == 1_150)
        #expect(model.chartPoints.dropLast().last?.liquidity == 900)
    }

    @Test func ledgerSearchStaysInTheAccount() async throws {
        let savings = try await addAccount("Risparmi", initialBalance: 1_000)
        let model = AccountLedgerModel(accountID: savings.id, movements: database.movements)
        model.searchText = "spesa"
        #expect(model.query.accountID == savings.id)
        #expect(model.query.searchText == "spesa")
        #expect(model.query.period == nil, "Nel conto si cerca in tutti i periodi")
        #expect(model.isSearching)
    }
}

/// Il patrimonio con l'andamento (MIGLIORIE-GRAFICHE C2). "Oggi" è il 15 dicembre 2026.
extension AccountsModelsTests {
    @Test func netWorthTrendCoversTheLastMonths() async throws {
        let savings = try await addAccount("Risparmi", initialBalance: 1_000)
        try await spend(100, on: "2026-11-02", from: savings)
        try await transfer(300, on: "2026-12-03", from: main, to: savings)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12)))
        let all = NetWorthModel(monthCount: 6, movements: database.movements, now: now, calendar: calendar)
        let account = NetWorthModel(account: savings.id, monthCount: 6, movements: database.movements, now: now, calendar: calendar)
        let tasks = [
            Task { await all.observeBalances() },
            Task { await all.observeHistory() },
            Task { await account.observeBalances() },
            Task { await account.observeHistory() },
        ]
        defer { tasks.forEach { $0.cancel() } }
        try await waitUntil { all.trend != nil && account.trend != nil && all.hasLoaded && account.hasLoaded }

        // Tutti i conti: il trasferimento non cambia il totale, la spesa sì.
        let allTrend = try #require(all.trend)
        #expect(allTrend.points.count == 6)
        #expect(allTrend.points.last?.month == YearMonth(year: 2026, month: 12))
        #expect(allTrend.points.last?.total == all.total)
        #expect(allTrend.change == -100)

        // Il conto: −100 a novembre, +300 a dicembre.
        let accountTrend = try #require(account.trend)
        #expect(accountTrend.points.last?.total == account.total)
        #expect(account.total == 1_200)
        #expect(accountTrend.change == 200)
    }
}

/// Gli asset già posseduti non sono un guadagno: il patrimonio non salta il giorno del carico (C2).
extension AccountsModelsTests {
    @Test func assetAlreadyOwnedDoesNotChangeTheTrend() async throws {
        let broker = try await addAccount("Broker")
        let day = try #require(Day(string: "2026-12-06"))
        // Valore 10.000,00 €, prezzo medio di carico 5.000,00 €: conta solo per il profitto.
        let asset = try await database.assets.createAsset(
            AssetDraft(name: "ETF", symbol: "ETF", kind: .etf),
            in: broker.id,
            firstTrade: AssetTradeDraft(kind: .opening, quantity: AssetUnits.perUnit, amount: 500_000, date: day)
        )
        try await database.instruments.setPrice(asset.instrumentID, price: 10_000 * AssetUnits.perUnit, date: day)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12)))
        let model = NetWorthModel(monthCount: 6, movements: database.movements, now: now, calendar: calendar)
        let tasks = [
            Task { await model.observeBalances() },
            Task { await model.observeHistory() },
        ]
        defer { tasks.forEach { $0.cancel() } }
        try await waitUntil { model.hasLoaded && model.trend != nil && model.investments > 0 }

        let trend = try #require(model.trend)
        #expect(Set(trend.points.map(\.total)).count == 1, "Nessun salto nel grafico")
        #expect(trend.points.last?.total == model.total)
        #expect(trend.change == 0)
        #expect(trend.points.first?.openingPricedAssets == 1)
        #expect(trend.points.last?.openingPricedAssets == 0)
    }
}
