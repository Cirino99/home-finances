import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

extension Fixture {
    /// Quantità intere per leggibilità; `amount` in unità minori.
    func tradeDraft(_ kind: AssetTradeKind, _ quantity: Int64, amount: Int64, on date: String = "2026-12-01") throws -> AssetTradeDraft {
        AssetTradeDraft(kind: kind, quantity: quantity * AssetUnits.perUnit, amount: amount, date: try #require(Day(string: date)))
    }

    @discardableResult
    func addAsset(
        _ name: String = "Vanguard FTSE All-World",
        symbol: String = "VWCE",
        in account: Account,
        first: AssetTradeDraft? = nil
    ) async throws -> Asset {
        try await database.assets.createAsset(AssetDraft(name: name, symbol: symbol, kind: .etf), in: account.id, firstTrade: first)
    }

    func holdings(of account: Account, includingArchived: Bool = true) async throws -> [AssetHolding] {
        try #require(try await database.assets.observeHoldings(account: account.id, includingArchived: includingArchived).firstValue())
    }

    func holding(_ asset: Asset) async throws -> AssetHolding {
        try #require(try await database.assets.observeHolding(asset.id).firstValue() ?? nil)
    }

    func balance(of account: Account) async throws -> AccountBalance {
        try #require(try await balances().first { $0.account.id == account.id })
    }
}

/// L'orologio della `Fixture` è fermo: due movimenti dello stesso giorno avrebbero la stessa data di creazione,
/// e il loro ordine dipenderebbe dall'id. Le vendite stanno quindi in un giorno successivo agli acquisti.
struct AssetRepositoryTests {
    // MARK: Creazione e liquidità

    @Test func buyingCreatesAssetAndReducesLiquidity() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 50_000))

        #expect(asset.currency == "EUR")
        #expect(asset.symbol == "VWCE")
        #expect(asset.currentPrice == 50 * AssetUnits.perUnit, "Il prezzo del primo acquisto")
        #expect(asset.currentPriceDate == Day(string: "2026-12-01"))

        let balance = try await fixture.balance(of: broker)
        #expect(balance.bought == 50_000)
        #expect(balance.balance == 50_000)
        #expect(balance.assetsValue == 50_000)
        #expect(balance.netWorth == 100_000)
        #expect(balance.openAssetCount == 1)

        let holding = try await fixture.holding(asset)
        #expect(holding.position.quantity == 10 * AssetUnits.perUnit)
        #expect(holding.position.averageCost == 50)
        #expect(holding.accountName == "Broker")
    }

    @Test func buyBeyondLiquidityIsRejectedAndLeavesNoAsset() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)

        await #expect(throws: AssetTradeError.insufficientLiquidity(available: 100_000)) {
            try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 1, amount: 100_001))
        }
        #expect(try await fixture.holdings(of: broker).isEmpty, "Niente asset a metà")

        // L'intera liquidità si può usare.
        try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 1, amount: 100_000))
        #expect(try await fixture.balance(of: broker).balance == 0)
    }

    @Test func buyIsRejectedWithNegativeLiquidity() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: -500)
        await #expect(throws: AssetTradeError.insufficientLiquidity(available: 0)) {
            try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 1, amount: 100))
        }
    }

    @Test func ownedAssetDoesNotTouchLiquidity() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 1_000)
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.opening, 5, amount: 10_000))

        let balance = try await fixture.balance(of: broker)
        #expect(balance.balance == 1_000)
        #expect(balance.assetsValue == 10_000, "Senza prezzo vale il costo di carico")
        #expect(balance.netWorth == 11_000)

        let holding = try await fixture.holding(asset)
        #expect(!holding.hasPrice, "Un carico non imposta il prezzo")
        #expect(holding.unrealized == nil)
    }

    @Test func sellingAddsLiquidityAndRealizes() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.sell, 4, amount: 48_000, on: "2026-12-03"), for: asset.id)

        let balance = try await fixture.balance(of: broker)
        #expect(balance.sold == 48_000)
        #expect(balance.balance == 48_000)

        let holding = try await fixture.holding(asset)
        #expect(holding.position.quantity == 6 * AssetUnits.perUnit)
        #expect(holding.position.averageCost == 100, "La vendita non cambia il prezzo medio")
        #expect(holding.position.realizedMinorUnits == 8_000)
        #expect(holding.asset.currentPrice == 120 * AssetUnits.perUnit, "Prezzo della vendita, più recente")
        #expect(holding.value == 72_000)
        #expect(holding.unrealized == 12_000)
    }

    @Test func saleBeyondHoldingsIsRejected() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 2, amount: 2_000))

        await #expect(throws: AssetTradeError.insufficientQuantity(available: 2 * AssetUnits.perUnit)) {
            try await fixture.database.assets.createTrade(try fixture.tradeDraft(.sell, 3, amount: 3_000, on: "2026-12-02"), for: asset.id)
        }
        // Prima dell'acquisto non c'era nulla.
        await #expect(throws: AssetTradeError.insufficientQuantity(available: 0)) {
            try await fixture.database.assets.createTrade(try fixture.tradeDraft(.sell, 1, amount: 1_000, on: "2026-11-30"), for: asset.id)
        }
        #expect(try await fixture.holding(asset).position.quantity == 2 * AssetUnits.perUnit)
    }

    @Test func sellingANewAssetIsRejected() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        await #expect(throws: AssetTradeError.insufficientQuantity(available: 0)) {
            try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.sell, 1, amount: 100))
        }
        #expect(try await fixture.holdings(of: broker).isEmpty)
    }

    // MARK: Modifica ed eliminazione

    @Test func editingAPastBuyCannotUncoverALaterSale() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 10_000))
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.sell, 8, amount: 9_000, on: "2026-12-05"), for: asset.id)
        let buy = try #require(try await fixture.trades(of: asset).first { $0.trade.kind == .buy }).trade

        await #expect(throws: AssetTradeError.insufficientQuantity(available: 5 * AssetUnits.perUnit)) {
            try await fixture.database.assets.updateTrade(buy.id, with: try fixture.tradeDraft(.buy, 5, amount: 5_000))
        }
        await #expect(throws: AssetTradeError.insufficientQuantity(available: 0)) {
            try await fixture.database.assets.deleteTrade(buy.id)
        }
        // Spostare l'acquisto dopo la vendita la lascerebbe scoperta.
        await #expect(throws: AssetTradeError.insufficientQuantity(available: 0)) {
            try await fixture.database.assets.updateTrade(buy.id, with: try fixture.tradeDraft(.buy, 10, amount: 10_000, on: "2026-12-06"))
        }
        #expect(try await fixture.holding(asset).position.quantity == 2 * AssetUnits.perUnit, "Nulla è cambiato")
    }

    @Test func editingABuyCanReuseItsOwnAmount() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        let buy = try #require(try await fixture.trades(of: asset).first).trade

        let updated = try await fixture.database.assets.updateTrade(buy.id, with: try fixture.tradeDraft(.buy, 12, amount: 100_000))
        #expect(updated.createdAt == buy.createdAt)
        #expect(try await fixture.balance(of: broker).balance == 0)

        await #expect(throws: AssetTradeError.insufficientLiquidity(available: 100_000)) {
            try await fixture.database.assets.updateTrade(buy.id, with: try fixture.tradeDraft(.buy, 12, amount: 100_001))
        }
    }

    @Test func deletingATradeRestoresLiquidity() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 30_000))
        let buy = try #require(try await fixture.trades(of: asset).first).trade

        try await fixture.database.assets.deleteTrade(buy.id)
        #expect(try await fixture.balance(of: broker).balance == 100_000)
        #expect(try await fixture.balance(of: broker).openAssetCount == 0)
        await #expect(throws: RepositoryError.notFound) {
            try await fixture.database.assets.deleteTrade(buy.id)
        }
    }

    // MARK: Prezzo

    @Test func olderTradeDoesNotOverwriteANewerPrice() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 1, amount: 10_000))
        try await fixture.database.assets.updatePrice(asset.id, price: 150 * AssetUnits.perUnit, date: try #require(Day(string: "2026-12-10")))

        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.buy, 1, amount: 12_000, on: "2026-12-05"), for: asset.id)
        #expect(try await fixture.holding(asset).asset.currentPrice == 150 * AssetUnits.perUnit)

        // Stesso giorno del prezzo inserito a mano: vale quello (PIANO-ANAGRAFICA-ASSET § 2.4).
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.buy, 1, amount: 16_000, on: "2026-12-10"), for: asset.id)
        #expect(try await fixture.holding(asset).asset.currentPrice == 150 * AssetUnits.perUnit, "Stesso giorno: vale il prezzo manuale")

        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.buy, 1, amount: 17_000, on: "2026-12-11"), for: asset.id)
        #expect(try await fixture.holding(asset).asset.currentPrice == 170 * AssetUnits.perUnit, "Un movimento più recente")
    }

    @Test func manualPriceWithEightDecimals() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker")
        let asset = try await fixture.addAsset("Shiba Inu", symbol: "SHIB", in: broker, first: try fixture.tradeDraft(.opening, 1_000_000, amount: 1_000))
        try await fixture.database.assets.updatePrice(asset.id, price: 1_234, date: try #require(Day(string: "2026-12-05")))

        let holding = try await fixture.holding(asset)
        #expect(holding.asset.currentPrice == 1_234)
        #expect(holding.value == 1_234, "1.000.000 × 0,00001234 = 12,34")

        await #expect(throws: AssetDraftError.priceNegative) {
            try await fixture.database.assets.updatePrice(asset.id, price: -1, date: try #require(Day(string: "2026-12-05")))
        }
    }

    // MARK: Aggregati del mese

    @Test func buysAndSellsCountInMonthlyTotalsButOwnedAssetsDoNot() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        try await fixture.addOperation(.expense, amount: 1_000, on: "2026-12-02")
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 30_000, on: "2026-12-03"))
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.sell, 5, amount: 20_000, on: "2026-12-04"), for: asset.id)
        try await fixture.addAsset("Oro", symbol: "XAU", in: broker, first: try fixture.tradeDraft(.opening, 1, amount: 50_000, on: "2026-12-05"))

        let month = try #require(YearMonth(year: 2026, month: 12))
        let totals = try #require(try await fixture.database.operations.observeTotals(for: month).firstValue())
        #expect(totals.expense == 31_000)
        #expect(totals.income == 20_000)

        let months = try #require(try await fixture.database.operations.observeMonthlyTotals(year: 2026).firstValue())
        #expect(months.first?.totals == totals)
        let years = try #require(try await fixture.database.operations.observeYearlyTotals().firstValue())
        #expect(years.first?.totals == totals)
    }

    /// Senza investimenti, come le Statistiche con "Includi investimenti" spento: solo le operazioni.
    @Test func monthlyTotalsCanLeaveInvestmentsOut() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        try await fixture.addOperation(.expense, amount: 1_000, on: "2026-12-02")
        try await fixture.addOperation(.income, amount: 4_000, on: "2026-12-03")
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 30_000, on: "2026-12-03"))
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.sell, 5, amount: 20_000, on: "2026-12-04"), for: asset.id)
        let operationsOnly = PeriodTotals(income: 4_000, expense: 1_000)

        let months = try #require(
            try await fixture.database.operations.observeMonthlyTotals(year: 2026, includingInvestments: false).firstValue()
        )
        #expect(months.first?.totals == operationsOnly)
        let years = try #require(
            try await fixture.database.operations.observeYearlyTotals(includingInvestments: false).firstValue()
        )
        #expect(years.first?.totals == operationsOnly)

        // Di default, come nei segmenti Mesi e Anni, ci sono.
        let withInvestments = try #require(try await fixture.database.operations.observeMonthlyTotals(year: 2026).firstValue())
        #expect(withInvestments.first?.totals == PeriodTotals(income: 24_000, expense: 31_000))
    }

    // MARK: Archiviazione

    @Test func archivedAssetCannotBeBoughtButCanBeSold() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 2, amount: 2_000))
        try await fixture.database.assets.setArchived(asset.id, isArchived: true)

        await #expect(throws: AssetTradeError.assetArchived) {
            try await fixture.database.assets.createTrade(try fixture.tradeDraft(.buy, 1, amount: 1_000), for: asset.id)
        }
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.sell, 2, amount: 2_500, on: "2026-12-02"), for: asset.id)

        #expect(try await fixture.holdings(of: broker, includingArchived: false).isEmpty)
        #expect(try await fixture.holdings(of: broker).count == 1)
    }

    @Test func assetWithTradesIsArchivedOtherwiseDeleted() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        let traded = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 1, amount: 1_000))
        let empty = try await fixture.addAsset("Vuoto", symbol: "VUOTO", in: broker)

        #expect(try await fixture.database.assets.remove(traded.id) == .archived)
        #expect(try await fixture.database.assets.remove(empty.id) == .deleted)
        #expect(try await fixture.holdings(of: broker).map(\.asset.id) == [traded.id])
    }

    @Test func accountWithAssetsIsArchivedNotDeleted() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker")
        try await fixture.addAsset(in: broker)
        #expect(try await fixture.database.accounts.remove(broker.id) == .archived)
    }

    @Test func archivedAccountsAssetsStayInNetWorth() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker")
        try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.opening, 1, amount: 7_000))
        try await fixture.database.accounts.setArchived(broker.id, isArchived: true)

        let balances = try await fixture.balances()
        #expect(AccountBalance.totalAssets(of: balances) == 7_000)
        #expect(AccountBalance.totalNetWorth(of: balances) == 7_000)
    }

    // MARK: Lettura

    @Test func holdingsKeepCreationOrderAndTradesAreNewestFirst() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        let first = try await fixture.addAsset("Primo", symbol: "PRIMO", in: broker)
        let second = try await fixture.addAsset("Secondo", symbol: "SECONDO", in: broker)
        #expect(try await fixture.holdings(of: broker).map(\.asset.id) == [first.id, second.id])

        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.buy, 1, amount: 100, on: "2026-12-01"), for: first.id)
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.buy, 1, amount: 200, on: "2026-12-02"), for: first.id)
        let trades = try await fixture.trades(of: first)
        #expect(trades.map(\.trade.amount) == [200, 100])
        #expect(trades.first?.accountName == "Broker")
        #expect(trades.first?.asset.id == first.id)
    }

    @Test func assetNameAndSymbolAreNormalized() async throws {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker")
        let asset = try await fixture.addAsset("  Bitcoin ", symbol: " btc ", in: broker)
        #expect(asset.name == "Bitcoin")
        #expect(asset.symbol == "BTC")

        await #expect(throws: AssetDraftError.symbolEmpty, "Il simbolo non si può togliere") {
            try await fixture.database.assets.updateAsset(asset.id, with: AssetDraft(name: "Bitcoin", symbol: "", kind: .crypto))
        }
        try await fixture.database.assets.updateAsset(asset.id, with: AssetDraft(name: "Bitcoin", symbol: "btc", kind: .crypto))
        let updated = try await fixture.holding(asset).asset
        #expect(updated.symbol == "BTC")
        #expect(updated.kind == .crypto)
    }
}

extension Fixture {
    func trades(of asset: Asset) async throws -> [AssetTradeListItem] {
        try #require(try await database.assets.observeTrades(asset: asset.id).firstValue())
    }
}

/// Acquisti e vendite nell'elenco dei movimenti (§ 8.3, § 8.9).
struct AssetMovementListTests {
    /// Un'operazione il 1° dicembre, un acquisto il 2, una vendita il 3, un asset posseduto il 4.
    func makeFixture() async throws -> (Fixture, Account, Asset) {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 100_000)
        try await fixture.addOperation(.expense, amount: 500, on: "2026-12-01", note: "Spesa")
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 30_000, on: "2026-12-02"))
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.sell, 4, amount: 15_000, on: "2026-12-03"), for: asset.id)
        try await fixture.addAsset("Oro", symbol: "XAU", in: broker, first: try fixture.tradeDraft(.opening, 1, amount: 50_000, on: "2026-12-04"))
        return (fixture, broker, asset)
    }

    @Test func tradesAreMovementsButOwnedAssetsAreNot() async throws {
        let (fixture, _, asset) = try await makeFixture()
        let movements = try await fixture.movements()
        #expect(movements.count == 3)
        guard case .assetTrade(let sale) = movements.first else {
            Issue.record("Il movimento più recente è la vendita")
            return
        }
        #expect(sale.trade.kind == .sell)
        #expect(sale.asset.id == asset.id)
        #expect(sale.accountName == "Broker")
        #expect(movements.map { $0.signedAmount(for: nil) } == [15_000, -30_000, -500])
    }

    @Test func investmentFilterAndAccountFilter() async throws {
        let (fixture, broker, _) = try await makeFixture()
        #expect(try await fixture.movements(MovementQuery(kind: .investment)).count == 2)
        #expect(try await fixture.movements(MovementQuery(kind: .expense)).count == 1, "Uscite: solo le operazioni")
        #expect(try await fixture.movements(MovementQuery(accountID: broker.id)).count == 2)
        #expect(try await fixture.movements(MovementQuery(accountID: fixture.account.id)).count == 1)
        #expect(try await fixture.movements(MovementQuery(categoryID: fixture.expenseCategory.id)).count == 1)
        let month = try #require(YearMonth(year: 2026, month: 12))
        #expect(try await fixture.movements(MovementQuery(period: .month(month), kind: .investment)).count == 2)
    }

    @Test func searchFindsTradesBySymbolAndName() async throws {
        let (fixture, _, _) = try await makeFixture()
        #expect(try await fixture.movements(MovementQuery(searchText: "vwce")).count == 2)
        #expect(try await fixture.movements(MovementQuery(searchText: "All-World")).count == 2)
        #expect(try await fixture.movements(MovementQuery(searchText: "XAU")).isEmpty, "Il carico non è un movimento")
    }
}
