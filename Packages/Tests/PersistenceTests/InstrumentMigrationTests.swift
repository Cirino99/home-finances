import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

/// Migrazione `v5` dei dati esistenti (PIANO-ANAGRAFICA-ASSET § 2.3).
struct InstrumentMigrationTests {
    /// Un database della `v4` su file, scritto come l'avrebbe scritto l'app di prima, poi aperto con l'app di ora.
    final class Version4File {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "InstrumentMigrationTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let url: URL
        let queue: DatabaseQueue

        init() throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            url = folder.appending(path: "db.sqlite")
            queue = try DatabaseQueue(path: url.path)
            try AppDatabase.migrator.migrate(queue, upTo: "v4")
        }

        deinit {
            try? FileManager.default.removeItem(at: folder)
        }

        func account(_ name: String, balance: Int64 = 0) throws -> String {
            let id = UUID().uuidString
            try queue.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO account (id, name, currency, initial_balance, created_at, updated_at)
                        VALUES (?, ?, 'EUR', ?, '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')
                        """,
                    arguments: [id, name, balance]
                )
            }
            return id
        }

        /// `price` in euro interi; `updated` dice quale asset è stato modificato per ultimo.
        func asset(
            _ name: String,
            symbol: String?,
            in account: String,
            price: Int64? = nil,
            on date: String? = nil,
            sortOrder: Int = 0,
            updated: Int = 0
        ) throws -> String {
            let id = UUID().uuidString
            try queue.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO asset (id, account_id, name, symbol, kind, currency, current_price, current_price_date,
                                           sort_order, created_at, updated_at)
                        VALUES (?, ?, ?, ?, 'etf', 'EUR', ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        id, account, name, symbol, price.map { $0 * AssetUnits.perUnit }, date, sortOrder,
                        String(format: "2026-01-01T00:00:%02d.000Z", sortOrder),
                        String(format: "2026-01-02T00:00:%02d.000Z", updated),
                    ]
                )
            }
            return id
        }

        func trade(_ kind: AssetTradeKind, _ quantity: Int64, amount: Int64, of asset: String, on date: String) throws {
            try queue.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO asset_trade (id, asset_id, kind, quantity, amount, date, created_at, updated_at)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        UUID().uuidString, asset, kind.rawValue, quantity * AssetUnits.perUnit, amount, date,
                        date + "T00:00:00.000Z", date + "T00:00:00.000Z",
                    ]
                )
            }
        }

        func transfer(_ quantity: Int64, from: String, to: String, on date: String) throws {
            try queue.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO asset_transfer (id, from_asset_id, to_asset_id, quantity, date, created_at, updated_at)
                        VALUES (?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        UUID().uuidString, from, to, quantity * AssetUnits.perUnit, date,
                        date + "T00:00:00.000Z", date + "T00:00:00.000Z",
                    ]
                )
            }
        }

        /// Chiude il file della `v4` e lo riapre con l'app di ora, che esegue la `v5`.
        func open() throws -> AppDatabase {
            try queue.close()
            return try AppDatabase.open(at: url)
        }
    }

    func id(_ string: String) throws -> AssetID {
        AssetID(rawValue: try #require(UUID(uuidString: string)))
    }

    @Test func assetsWithTheSameSymbolOrNameBecomeOneInstrument() async throws {
        let file = try Version4File()
        let broker = try file.account("Broker", balance: 200_000)
        let wallet = try file.account("Wallet")
        // Stesso simbolo scritto in modo diverso; il secondo è stato modificato per ultimo.
        let brokerETF = try file.asset("Vanguard", symbol: "VWCE", in: broker, price: 110, on: "2026-12-05", updated: 1)
        let walletETF = try file.asset("Vanguard FTSE All-World", symbol: "vwce", in: wallet, price: 120, on: "2026-12-06", updated: 2)
        // Senza simbolo: conta il nome, senza distinguere maiuscole e minuscole.
        let brokerGold = try file.asset("Oro", symbol: nil, in: broker)
        let walletGold = try file.asset("oro", symbol: nil, in: wallet)
        try file.trade(.opening, 1, amount: 50_000, of: brokerGold, on: "2026-12-01")
        try file.trade(.opening, 1, amount: 40_000, of: walletGold, on: "2026-12-01")
        try file.trade(.buy, 10, amount: 100_000, of: brokerETF, on: "2026-12-01")
        try file.transfer(2, from: brokerETF, to: walletETF, on: "2026-12-02")

        let database = try file.open()
        let holdings = try await database.writer.read { db in try GRDBAssetRepository.fetchHoldings(in: db) }
        #expect(holdings.count == 4, "Una posizione per ogni asset di prima")
        #expect(Set(holdings.map(\.asset.instrumentID)).count == 2, "Due strumenti: l'ETF e l'oro")

        let etf = try #require(holdings.first { $0.asset.id == (try? id(brokerETF)) })
        let walletHolding = try #require(holdings.first { $0.asset.id == (try? id(walletETF)) })
        #expect(etf.asset.instrumentID == walletHolding.asset.instrumentID)
        #expect(etf.asset.name == "Vanguard FTSE All-World", "Dall'asset modificato per ultimo")
        #expect(etf.asset.currentPrice == 120 * AssetUnits.perUnit, "L'ultimo prezzo dello storico vale per tutti i conti")
        #expect(etf.position.quantity == 8 * AssetUnits.perUnit)
        #expect(walletHolding.position.quantity == 2 * AssetUnits.perUnit)
        #expect(walletHolding.position.averageCost == 100, "Il trasferimento conserva il prezzo medio")

        let balances = try #require(try await database.movements.observeBalances().firstValue())
        #expect(balances.first { $0.account.name == "Broker" }?.balance == 100_000, "Liquidità invariata")
    }

    @Test func twoAssetsOfTheSameInstrumentInOneAccountBecomeOnePosition() async throws {
        let file = try Version4File()
        let broker = try file.account("Broker", balance: 300_000)
        let first = try file.asset("VWCE", symbol: "VWCE", in: broker, sortOrder: 0)
        let second = try file.asset("Vanguard", symbol: "VWCE", in: broker, sortOrder: 1)
        try file.trade(.buy, 10, amount: 100_000, of: first, on: "2026-12-01")
        try file.trade(.buy, 10, amount: 120_000, of: second, on: "2026-12-02")
        try file.trade(.sell, 5, amount: 60_000, of: second, on: "2026-12-03")

        let database = try file.open()
        let holdings = try await database.writer.read { db in try GRDBAssetRepository.fetchHoldings(in: db) }
        let holding = try #require(holdings.first)
        #expect(holdings.count == 1)
        #expect(holding.asset.id == (try id(first)), "Resta la prima posizione del conto")
        #expect(holding.position.quantity == 15 * AssetUnits.perUnit)
        #expect(holding.position.averageCost == 110, "Il prezzo medio complessivo")
        let trades = try #require(try await database.assets.observeTrades(asset: holding.asset.id).firstValue())
        #expect(trades.count == 3, "I movimenti della seconda passano alla prima")

        let balances = try #require(try await database.movements.observeBalances().firstValue())
        // 300.000 − 100.000 − 120.000 + 60.000.
        let balance = try #require(balances.first?.balance)
        #expect(balance == 140_000, "Liquidità invariata")
    }

    @Test func pricesBecomeAHistory() async throws {
        let file = try Version4File()
        let broker = try file.account("Broker", balance: 200_000)
        // Il prezzo attuale di prima è quello della vendita del 3: viene dal movimento.
        let asset = try file.asset("VWCE", symbol: "VWCE", in: broker, price: 120, on: "2026-12-03")
        try file.trade(.buy, 10, amount: 100_000, of: asset, on: "2026-12-01")
        try file.trade(.sell, 5, amount: 60_000, of: asset, on: "2026-12-03")

        let database = try file.open()
        let prices = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM instrument_price ORDER BY date").map(InstrumentPrice.init(row:))
        }
        #expect(prices.map(\.date.string) == ["2026-12-01", "2026-12-03"])
        #expect(prices.map(\.price) == [100 * AssetUnits.perUnit, 120 * AssetUnits.perUnit])
        #expect(prices.map(\.source) == [.trade, .trade], "Il prezzo attuale coincide con la vendita del giorno")
    }

    @Test func manualPriceStaysManual() async throws {
        let file = try Version4File()
        let broker = try file.account("Broker", balance: 200_000)
        let asset = try file.asset("VWCE", symbol: "VWCE", in: broker, price: 130, on: "2026-12-03")
        try file.trade(.buy, 10, amount: 100_000, of: asset, on: "2026-12-03")

        let database = try file.open()
        let price = try #require(try await database.writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM instrument_price").map(InstrumentPrice.init(row:))
        })
        #expect(price.price == 130 * AssetUnits.perUnit)
        #expect(price.source == .manual, "Diverso dal movimento del giorno: inserito a mano")
    }

    @Test func databaseWithoutAssetsMigrates() async throws {
        let file = try Version4File()
        _ = try file.account("Conto")
        let database = try file.open()
        let tables = try await database.writer.read { db in
            (try db.tableExists("instrument"), try db.tableExists("instrument_price"))
        }
        #expect(tables.0 && tables.1)
    }
}

/// Lo stesso strumento su più conti (PIANO-ANAGRAFICA-ASSET § 2.4, § 2.6).
struct SharedInstrumentTests {
    func makeFixture() async throws -> (Fixture, broker: Account, wallet: Account) {
        let fixture = try await Fixture()
        let broker = try await fixture.addAccount("Broker", initialBalance: 300_000)
        let wallet = try await fixture.addAccount("Wallet", initialBalance: 300_000)
        return (fixture, broker, wallet)
    }

    @Test func sameSymbolOnTwoAccountsSharesTheInstrumentAndThePrice() async throws {
        let (fixture, broker, wallet) = try await makeFixture()
        let first = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        // Stessi nome e simbolo, scritti in un altro modo: è lo stesso strumento.
        let second = try await fixture.addAsset("vanguard ftse all-world", symbol: "vwce", in: wallet)
        #expect(first.instrumentID == second.instrumentID)
        #expect(second.name == "Vanguard FTSE All-World", "Lo strumento c'era già: resta il suo nome")
        let other = try await fixture.addAsset("Vanguard", symbol: "VWCE", in: wallet)
        #expect(other.instrumentID != first.instrumentID, "Un altro nome: un altro strumento")

        try await fixture.database.assets.updatePrice(second.id, price: 130 * AssetUnits.perUnit, date: try #require(Day(string: "2026-12-05")))
        #expect(try await fixture.holding(first).asset.currentPrice == 130 * AssetUnits.perUnit, "Un prezzo per tutti i conti")
    }

    @Test func buyingTheSameInstrumentAgainUsesThePosition() async throws {
        let (fixture, broker, _) = try await makeFixture()
        let first = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        let again = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 5, amount: 60_000, on: "2026-12-02"))
        #expect(again.id == first.id)
        #expect(try await fixture.holding(first).position.quantity == 15 * AssetUnits.perUnit)
    }

    @Test func renamingToAnotherInstrumentsNameAndSymbolIsRejected() async throws {
        let (fixture, broker, _) = try await makeFixture()
        let etf = try await fixture.addAsset(in: broker)
        let gold = try await fixture.addAsset("Oro", symbol: "XAU", in: broker)
        await #expect(throws: InstrumentError.alreadyExists(etf.instrumentID)) {
            try await fixture.database.assets.updateAsset(
                gold.id, with: AssetDraft(name: "Vanguard FTSE All-World", symbol: "vwce", kind: .commodity)
            )
        }
    }

    @Test func tradePriceFollowsEditsAndDeletions() async throws {
        let (fixture, broker, _) = try await makeFixture()
        let asset = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        try await fixture.database.assets.createTrade(try fixture.tradeDraft(.buy, 10, amount: 120_000, on: "2026-12-02"), for: asset.id)
        #expect(try await fixture.holding(asset).asset.currentPrice == 120 * AssetUnits.perUnit)

        let latest = try #require(try await fixture.trades(of: asset).first).trade
        try await fixture.database.assets.updateTrade(latest.id, with: try fixture.tradeDraft(.buy, 10, amount: 110_000, on: "2026-12-02"))
        #expect(try await fixture.holding(asset).asset.currentPrice == 110 * AssetUnits.perUnit, "Il prezzo segue la modifica")

        try await fixture.database.assets.deleteTrade(latest.id)
        let holding = try await fixture.holding(asset)
        #expect(holding.asset.currentPrice == 100 * AssetUnits.perUnit, "Senza il movimento, torna il prezzo del giorno prima")
        #expect(holding.asset.currentPriceDate == Day(string: "2026-12-01"))
    }

    @Test func transferBetweenDifferentInstrumentsIsRejected() async throws {
        let (fixture, broker, wallet) = try await makeFixture()
        let etf = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        let gold = try await fixture.addAsset("Oro", symbol: "XAU", in: wallet)
        await #expect(throws: AssetTransferError.differentInstrument) {
            try await fixture.database.assets.createTransfer(
                AssetTransferDraft(quantity: AssetUnits.perUnit, date: try #require(Day(string: "2026-12-02"))),
                from: etf.id,
                to: .existing(gold.id)
            )
        }
    }

    @Test func transferToAnAccountWithThePositionUsesIt() async throws {
        let (fixture, broker, wallet) = try await makeFixture()
        let etf = try await fixture.addAsset(in: broker, first: try fixture.tradeDraft(.buy, 10, amount: 100_000))
        let existing = try await fixture.addAsset(in: wallet, first: try fixture.tradeDraft(.opening, 1, amount: 9_000))
        let transfer = try await fixture.database.assets.createTransfer(
            AssetTransferDraft(quantity: 2 * AssetUnits.perUnit, date: try #require(Day(string: "2026-12-02"))),
            from: etf.id,
            to: .newAsset(in: wallet.id)
        )
        #expect(transfer.toAssetID == existing.id, "Nessuna posizione doppia")
        #expect(try await fixture.holding(existing).position.quantity == 3 * AssetUnits.perUnit)
    }
}
