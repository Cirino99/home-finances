import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

struct SchemaTests {
    @Test func migrationCreatesTablesAndIndexes() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.read { db in
            for table in ["account", "category", "operation", "app_metadata"] {
                #expect(try db.tableExists(table), "Manca la tabella \(table)")
            }
            let indexes = try db.indexes(on: "operation").map(\.name)
            for index in ["idx_operation_date", "idx_operation_category", "idx_operation_balance"] {
                #expect(indexes.contains(index), "Manca l'indice \(index)")
            }
        }
    }

    @Test func migrationGeneratesDatabaseID() throws {
        let first = try AppDatabase.inMemory().metadata()
        let second = try AppDatabase.inMemory().metadata()
        #expect(UUID(uuidString: first.databaseID) != nil)
        #expect(first.databaseID != second.databaseID)
        #expect(first.lastModifiedAt == nil)
    }

    @Test func seedInsertsDefaultDataOnce() async throws {
        let database = try AppDatabase.inMemory()
        #expect(try !database.isSeeded())

        try await database.seedIfNeeded(currency: "EUR")
        try await database.seedIfNeeded(currency: "USD")
        #expect(try database.isSeeded())

        let accounts = try #require(try await database.accounts.observeAccounts(includingArchived: true).firstValue())
        #expect(accounts.map(\.name) == [DefaultData.accountName])
        #expect(accounts.first?.currency == "EUR", "Il secondo seed non deve cambiare nulla")

        let categories = try #require(try await database.categories.observeCategories(includingArchived: true).firstValue())
        #expect(categories.map(\.name) == DefaultData.categories.map(\.name))
        #expect(categories.map(\.kind) == DefaultData.categories.map(\.kind))
    }

    @Test(arguments: ["", "eur", "EURO", "E1R"])
    func seedRejectsInvalidCurrency(currency: String) async throws {
        let database = try AppDatabase.inMemory()
        await #expect(throws: PersistenceError.invalidCurrency(currency)) {
            try await database.seedIfNeeded(currency: currency)
        }
        #expect(try !database.isSeeded())
    }

    @Test func databaseEnforcesAmountAndKindChecks() async throws {
        let fixture = try await Fixture()
        let insert = """
            INSERT INTO operation (id, kind, amount, currency, date, account_id, category_id, created_at, updated_at)
            VALUES (?, ?, ?, 'EUR', '2026-10-30', ?, ?, 'x', 'x')
            """
        for (kind, amount) in [("expense", 0), ("expense", -1), ("other", 100)] {
            #expect(throws: DatabaseError.self) {
                try fixture.execute(insert, arguments: [
                    UUID().uuidString, kind, amount,
                    fixture.account.id.databaseValue, fixture.expenseCategory.id.databaseValue,
                ])
            }
        }
    }

    @Test func foreignKeysRestrictDeletion() async throws {
        let fixture = try await Fixture()
        try await fixture.addOperation(.expense, amount: 100, on: "2026-10-30")

        for (table, id) in [
            ("account", fixture.account.id.databaseValue),
            ("category", fixture.expenseCategory.id.databaseValue),
        ] {
            #expect(throws: DatabaseError.self) {
                try fixture.execute("DELETE FROM \(table) WHERE id = ?", arguments: [id])
            }
        }
    }

    @Test func migrationCreatesTransferTable() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.read { db in
            #expect(try db.tableExists("transfer"))
            let indexes = try db.indexes(on: "transfer").map(\.name)
            for index in ["idx_transfer_date", "idx_transfer_from", "idx_transfer_to"] {
                #expect(indexes.contains(index), "Manca l'indice \(index)")
            }
        }
        #expect(AppDatabase.migrator.migrations == ["v1", "v2"], "Lo schema consolidato prima del rilascio, poi tipo e colore del conto")
    }

    @Test func migrationCreatesAssetTables() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.read { db in
            #expect(try db.tableExists("asset"))
            #expect(try db.tableExists("asset_trade"))
            let indexes = try db.indexes(on: "asset").map(\.name) + db.indexes(on: "asset_trade").map(\.name)
            for index in ["idx_asset_instrument", "idx_asset_trade_asset", "idx_asset_trade_date"] {
                #expect(indexes.contains(index), "Manca l'indice \(index)")
            }
        }
    }

    @Test func databaseEnforcesAssetChecks() async throws {
        let fixture = try await Fixture()
        let asset = try await fixture.database.assets.createAsset(
            AssetDraft(name: "Oro", symbol: "XAU", kind: .commodity), in: fixture.account.id, firstTrade: nil
        )
        let insertTrade = """
            INSERT INTO asset_trade (id, asset_id, kind, quantity, amount, date, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, '2026-12-01', '2026-12-01T00:00:00.000Z', '2026-12-01T00:00:00.000Z')
            """
        for (kind, quantity, amount) in [("buy", 0, 100), ("buy", 1, 0), ("gift", 1, 100)] as [(String, Int, Int)] {
            #expect(throws: DatabaseError.self) {
                try fixture.execute(insertTrade, arguments: [UUID().uuidString, asset.id.databaseValue, kind, quantity, amount])
            }
        }
        #expect(throws: DatabaseError.self) {
            try fixture.execute("UPDATE instrument SET kind = 'house' WHERE id = ?", arguments: [asset.instrumentID.databaseValue])
        }
        #expect(throws: DatabaseError.self) {
            try fixture.execute(
                "INSERT INTO instrument_price (instrument_id, date, price, source, updated_at) VALUES (?, '2026-12-01', -1, 'manual', 'x')",
                arguments: [asset.instrumentID.databaseValue]
            )
        }
        #expect(throws: DatabaseError.self, "Una posizione per strumento in ogni conto") {
            try fixture.execute(
                "INSERT INTO asset (id, account_id, instrument_id, created_at, updated_at) VALUES (?, ?, ?, 'x', 'x')",
                arguments: [UUID().uuidString, fixture.account.id.databaseValue, asset.instrumentID.databaseValue]
            )
        }
        // Il vincolo sulla coppia nome + simbolo sta nel database, non solo nel repository (decisione 8).
        let insertInstrument = """
            INSERT INTO instrument (id, name, symbol, kind, currency, created_at, updated_at)
            VALUES (?, ?, ?, 'commodity', 'EUR', 'x', 'x')
            """
        #expect(throws: DatabaseError.self, "Stessi nome e simbolo, in maiuscolo") {
            try fixture.execute(insertInstrument, arguments: [UUID().uuidString, "ORO", "xau"])
        }
        try fixture.execute(insertInstrument, arguments: [UUID().uuidString, "Oro fisico", "XAU"])
        #expect(throws: DatabaseError.self, "La stessa coppia di nuovo") {
            try fixture.execute(insertInstrument, arguments: [UUID().uuidString, "oro FISICO", "Xau"])
        }
        #expect(throws: DatabaseError.self, "RESTRICT: un conto con asset non si cancella") {
            try fixture.execute("DELETE FROM account WHERE id = ?", arguments: [fixture.account.id.databaseValue])
        }
    }

    @Test func databaseEnforcesTransferChecks() async throws {
        let fixture = try await Fixture()
        let other = try await fixture.addAccount()
        let insert = """
            INSERT INTO transfer (id, amount, currency, date, from_account_id, to_account_id, created_at, updated_at)
            VALUES (?, ?, 'EUR', '2026-11-07', ?, ?, 'x', 'x')
            """
        let cases: [(Int64, AccountID, AccountID)] = [
            (0, fixture.account.id, other.id),
            (-1, fixture.account.id, other.id),
            (100, fixture.account.id, fixture.account.id),
            (100, fixture.account.id, AccountID()),
        ]
        for (amount, from, to) in cases {
            #expect(throws: DatabaseError.self) {
                try fixture.execute(insert, arguments: [UUID().uuidString, amount, from.databaseValue, to.databaseValue])
            }
        }
    }

    @Test func transfersRestrictAccountDeletion() async throws {
        let fixture = try await Fixture()
        let from = try await fixture.addAccount("Da")
        let to = try await fixture.addAccount("A")
        try await fixture.addTransfer(amount: 100, on: "2026-11-07", from: from, to: to)

        for account in [from, to] {
            #expect(throws: DatabaseError.self) {
                try fixture.execute("DELETE FROM account WHERE id = ?", arguments: [account.id.databaseValue])
            }
        }
    }

    /// Vincoli dello schema consolidato (PIANO-CONSOLIDAMENTO-DB, decisioni 3 e 8).
    @Test func databaseEnforcesNamesAndDates() async throws {
        let fixture = try await Fixture()
        #expect(throws: DatabaseError.self, "Due conti con lo stesso nome, in maiuscolo") {
            try fixture.execute(
                "INSERT INTO account (id, name, currency, created_at, updated_at) VALUES (?, ?, 'EUR', 'x', 'x')",
                arguments: [UUID().uuidString, fixture.account.name.uppercased()]
            )
        }
        let insertCategory = """
            INSERT INTO category (id, name, kind, symbol, color, created_at, updated_at)
            VALUES (?, ?, ?, 'tag', 'blue', 'x', 'x')
            """
        #expect(throws: DatabaseError.self, "Stesso nome nello stesso tipo") {
            try fixture.execute(insertCategory, arguments: [UUID().uuidString, fixture.expenseCategory.name.lowercased(), "expense"])
        }
        // Lo stesso nome in un altro tipo è un'altra categoria.
        try fixture.execute(insertCategory, arguments: [UUID().uuidString, fixture.expenseCategory.name, "income"])

        #expect(throws: DatabaseError.self, "Una data fuori formato") {
            try fixture.execute(
                """
                INSERT INTO operation (id, kind, amount, currency, date, account_id, category_id, created_at, updated_at)
                VALUES (?, 'expense', 100, 'EUR', '5/12/2026', ?, ?, 'x', 'x')
                """,
                arguments: [UUID().uuidString, fixture.account.id.databaseValue, fixture.expenseCategory.id.databaseValue]
            )
        }
        #expect(throws: DatabaseError.self, "Il simbolo è obbligatorio") {
            try fixture.execute(
                "INSERT INTO instrument (id, name, kind, currency, created_at, updated_at) VALUES (?, 'Oro', 'commodity', 'EUR', 'x', 'x')",
                arguments: [UUID().uuidString]
            )
        }
    }

    @Test func idsAreStoredAsText() async throws {
        let fixture = try await Fixture()
        let operation = try await fixture.addOperation(.expense, amount: 100, on: "2026-10-30")
        let row = try #require(try fixture.read { db in
            try Row.fetchOne(db, sql: "SELECT typeof(id) AS id_type, id, date, created_at FROM operation")
        })
        let idType: String = row["id_type"]
        let id: String = row["id"]
        let date: String = row["date"]
        let createdAt: String = row["created_at"]
        #expect(idType == "text")
        #expect(id == operation.id.rawValue.uuidString)
        #expect(date == "2026-10-30")
        #expect(createdAt.hasSuffix("Z"), "Timestamp in UTC")
    }
}

/// Copia di sicurezza prima delle migrazioni (PIANO-CONSOLIDAMENTO-DB § 2.3). Oggi c'è una sola migrazione:
/// il test ne aggiunge una finta, per avere un database con una migrazione da applicare.
struct MigrationBackupTests {
    static let key = "x'" + String(repeating: "5a", count: 32) + "'"

    @Test func pendingMigrationsAreBackedUpWithTheSameKey() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "MigrationBackupTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: AppDatabase.fileName)

        let database = try AppDatabase.open(at: url, encryptionKey: Self.key)
        try await database.seedIfNeeded(currency: "EUR")
        try database.close()

        var migrator = AppDatabase.migrator
        migrator.registerMigration("prova") { db in
            try db.execute(sql: "CREATE TABLE prova (id INTEGER PRIMARY KEY)")
        }
        let backup = folder.appending(path: "prima-migrazione.homefinances")
        #expect(try AppDatabase.backupBeforeMigrations(at: url, encryptionKey: Self.key, to: backup, migrator: migrator))
        #expect(AppDatabase.fileFormat(at: backup) == .encrypted, "Cifrata come il database")

        let copy = try AppDatabase.open(at: backup, encryptionKey: Self.key)
        #expect(try copy.isSeeded(), "Con i dati")
        try copy.close()

        // Già aggiornato, o ancora da creare: nessuna copia.
        let unneeded = folder.appending(path: "inutile.homefinances")
        #expect(!(try AppDatabase.backupBeforeMigrations(at: url, encryptionKey: Self.key, to: unneeded)))
        #expect(!FileManager.default.fileExists(atPath: unneeded.path))
        let missing = folder.appending(path: "mancante.sqlite")
        #expect(!(try AppDatabase.backupBeforeMigrations(at: missing, encryptionKey: Self.key, to: unneeded)))
    }
}

/// Migrazione v2: tipo e colore del conto (MIGLIORIE-GRAFICHE C3).
struct AccountKindMigrationTests {
    let timestamp = RawData.timestamp

    @Test func accountsWithAssetsBecomeBrokers() throws {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: "v1")
        let open = UUID().uuidString
        let closed = UUID().uuidString
        let plain = UUID().uuidString
        let instrument = UUID().uuidString
        try queue.write { db in
            for (id, name) in [(open, "Broker"), (closed, "Vecchio broker"), (plain, "Conto")] {
                try db.execute(
                    sql: "INSERT INTO account (id, name, currency, created_at, updated_at) VALUES (?, ?, 'EUR', ?, ?)",
                    arguments: [id, name, timestamp, timestamp]
                )
            }
            try db.execute(
                sql: """
                    INSERT INTO instrument (id, name, symbol, kind, currency, created_at, updated_at)
                    VALUES (?, 'ETF', 'ETF', 'etf', 'EUR', ?, ?)
                    """,
                arguments: [instrument, timestamp, timestamp]
            )
            // Un asset aperto, e uno chiuso e archiviato: contano entrambi.
            for (account, isArchived) in [(open, 0), (closed, 1)] {
                try db.execute(
                    sql: """
                        INSERT INTO asset (id, account_id, instrument_id, is_archived, created_at, updated_at)
                        VALUES (?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [UUID().uuidString, account, instrument, isArchived, timestamp, timestamp]
                )
            }
        }

        try AppDatabase.migrator.migrate(queue)

        let rows = try queue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM account").map(Account.init(row:))
        }
        let byName = Dictionary(uniqueKeysWithValues: rows.map { ($0.name, $0) })
        #expect(byName["Broker"]?.kind == .broker)
        #expect(byName["Vecchio broker"]?.kind == .broker)
        #expect(byName["Conto"]?.kind == .checking)
        // I colori scritti dalla migrazione sono quelli proposti per il tipo.
        #expect(byName["Broker"]?.color == AccountKind.broker.defaultColor)
        #expect(byName["Conto"]?.color == AccountKind.checking.defaultColor)
    }

    @Test func databaseRejectsUnknownAccountKinds() async throws {
        let fixture = try await Fixture()
        #expect(throws: DatabaseError.self) {
            try fixture.execute(
                "UPDATE account SET kind = 'bank' WHERE id = ?",
                arguments: [fixture.account.id.databaseValue]
            )
        }
    }

    @Test func seededAccountIsChecking() async throws {
        let fixture = try await Fixture()
        #expect(fixture.account.kind == .checking)
        #expect(fixture.account.color == AccountKind.checking.defaultColor)
    }
}
