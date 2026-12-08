import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

/// Export e import su file reali in cartelle temporanee (§ 11).
@MainActor
final class DatabaseStoreTests {
    let root = FileManager.default.temporaryDirectory
        .appending(path: "DatabaseStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    func databaseURL(_ name: String) -> URL {
        root.appending(path: name, directoryHint: .isDirectory).appending(path: AppDatabase.fileName)
    }

    /// Store su un proprio database, con dati iniziali e `operations` uscite da 1 euro.
    func makeStore(
        _ name: String,
        operations: Int = 0,
        encryptionKey: String? = nil,
        opener: ((URL, String?) throws -> AppDatabase)? = nil
    ) async throws -> DatabaseStore {
        let store = DatabaseStore(
            url: databaseURL(name),
            deviceName: "Test",
            temporaryDirectory: root.appending(path: "tmp-\(name)"),
            passwordIterations: 1000,
            opener: opener
        )
        // In chiaro di default: i casi del database cifrato sono nella loro sezione.
        await store.open(encryptionKey: encryptionKey)
        let database = try currentDatabase(of: store)
        try await database.seedIfNeeded(currency: "EUR")
        for index in 0..<operations {
            try await add(to: database, day: index + 1)
        }
        return store
    }

    func currentDatabase(of store: DatabaseStore) throws -> AppDatabase {
        guard case .ready(let database) = store.state else {
            throw DataTransferError.databaseUnavailable
        }
        return database
    }

    func add(to database: AppDatabase, day: Int) async throws {
        let accounts = try await first(database.accounts.observeAccounts(includingArchived: false))
        let categories = try await first(database.categories.observeCategories(includingArchived: false))
        try await database.operations.create(OperationDraft(
            kind: .expense,
            amount: 100,
            date: try #require(Day(year: 2026, month: 1, day: day)),
            accountID: try #require(accounts.first?.id),
            categoryID: try #require(categories.first { $0.kind == .expense }?.id)
        ))
    }

    func first<Value: Sendable>(_ stream: AsyncThrowingStream<Value, any Error>) async throws -> Value {
        for try await value in stream {
            return value
        }
        throw CancellationError()
    }

    func count(in store: DatabaseStore) async throws -> Int {
        try await currentDatabase(of: store).operations.allItems().count
    }

    /// Scrive un file e restituisce il percorso.
    func writeFile(_ data: Data, name: String = "file.homefinances") throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appending(path: name)
        try data.write(to: url)
        return url
    }

    /// Esporta un database valido e permette di manometterlo. `prepare` aggiunge dati prima dell'export.
    func tamperedExport(
        _ change: (Database) throws -> Void,
        prepare: (DatabaseStore) async throws -> Void = { _ in }
    ) async throws -> URL {
        let store = try await makeStore("source", operations: 1)
        try await prepare(store)
        let exported = try await store.exportDatabase()
        try tamper(fileAt: exported, change)
        return exported
    }

    /// Sincrona: in un contesto `async` si userebbe la variante che richiede una closure `@Sendable`.
    private func tamper(fileAt url: URL, _ change: (Database) throws -> Void) throws {
        let queue = try DatabaseQueue(path: url.path)
        try queue.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA foreign_keys = OFF")
            try change(db)
        }
        try queue.close()
    }

    // MARK: Export

    @Test func exportProducesCompactStandaloneFile() async throws {
        let store = try await makeStore("a", operations: 2)
        let exported = try await store.exportDatabase()

        #expect(exported.pathExtension == "homefinances")
        #expect(exported.lastPathComponent.hasPrefix("Home Finances Test "))
        let folder = try FileManager.default.contentsOfDirectory(atPath: exported.deletingLastPathComponent().path)
        #expect(folder == [exported.lastPathComponent], "Nessun file di appoggio accanto alla copia")

        let summary = try DatabaseInspector.validate(fileAt: exported)
        #expect(summary.movementCount == 2)
        #expect(summary.lastModifiedBy == "Test")
    }

    @Test func removingTemporaryFileDeletesIt() async throws {
        let store = try await makeStore("a")
        let exported = try await store.exportDatabase()
        store.removeTemporaryFile(exported)
        #expect(!FileManager.default.fileExists(atPath: exported.path))
    }

    @Test func leftoverTemporaryFilesAreRemovedAtLaunch() async throws {
        let store = try await makeStore("a")
        let exported = try await store.exportDatabase()

        _ = DatabaseStore(
            url: databaseURL("a"),
            deviceName: "Test",
            temporaryDirectory: root.appending(path: "tmp-a")
        )
        #expect(!FileManager.default.fileExists(atPath: exported.path))
    }

    @Test func exportDuringWritesIsConsistent() async throws {
        let store = try await makeStore("a", operations: 3)
        let database = try currentDatabase(of: store)

        async let export = store.exportDatabase()
        for day in 4...20 {
            try await add(to: database, day: day)
        }
        let summary = try DatabaseInspector.validate(fileAt: try await export)
        #expect((3...20).contains(summary.movementCount))
    }

    @Test func csvContainsEveryOperation() async throws {
        let store = try await makeStore("a", operations: 2)
        let csv = try await store.exportCSV()
        let text = try String(contentsOf: csv, encoding: .utf8)
        #expect(csv.pathExtension == "csv")
        #expect(text.contains(CSVDocument.header))
        #expect(text.components(separatedBy: "2026-01-").count == 3)
    }

    @Test func csvContainsTransfers() async throws {
        let store = try await makeStore("a", operations: 1)
        try await addTransfer(to: try currentDatabase(of: store))
        let text = try String(contentsOf: try await store.exportCSV(), encoding: .utf8)
        #expect(text.contains(";Trasferimento;2,50;EUR;;Conto principale → Risparmi;"))
    }

    @Test func reportContainsOnlyThePeriod() async throws {
        let store = try await makeStore("a", operations: 2)
        let january = try #require(YearMonth(year: 2026, month: 1))

        let report = try await store.exportReport(for: .month(january))
        #expect(report.lastPathComponent == "Home Finances 2026-01.csv")
        let text = try String(contentsOf: report, encoding: .utf8)
        #expect(text.contains("Totale uscite;2;2,00;100\r\n"))
        #expect(text.components(separatedBy: "\r\n2026-01-").count == 3)

        let february = try String(contentsOf: try await store.exportReport(for: .month(try #require(january.next))), encoding: .utf8)
        #expect(february.contains("Totale uscite;0;0,00;\r\n"))
        #expect(!february.contains("\r\n2026-01-"))

        let year = try await store.exportReport(for: .year(2026))
        #expect(year.lastPathComponent == "Home Finances 2026.csv")
    }

    // MARK: Trasferimenti

    /// Crea un secondo conto, se manca, e un trasferimento da 2,50 € verso di esso.
    func addTransfer(to database: AppDatabase) async throws {
        let accounts = try await first(database.accounts.observeAccounts(includingArchived: false))
        let main = try #require(accounts.first)
        var savings = accounts.first { $0.name == "Risparmi" }
        if savings == nil {
            savings = try await database.accounts.create(name: "Risparmi", currency: "EUR", initialBalance: 0)
        }
        let destination = try #require(savings)
        try await database.transfers.create(TransferDraft(
            amount: 250,
            date: try #require(Day(year: 2026, month: 2, day: 1)),
            fromAccountID: main.id,
            toAccountID: destination.id
        ))
    }

    func transferCount(in store: DatabaseStore) async throws -> Int {
        try await currentDatabase(of: store).movements.allMovements().filter { movement in
            if case .transfer = movement { true } else { false }
        }.count
    }

    /// File con lo schema dell'app e dati scritti direttamente in SQL, come un file esportato.
    func makeRawFile(operations: Int) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appending(path: "raw-\(UUID().uuidString).homefinances")
        let queue = try DatabaseQueue(path: url.path)
        try AppDatabase.migrator.migrate(queue, upTo: "v1")
        try queue.inDatabase { db in
            try RawData.insert(operations: operations, in: db)
        }
        try queue.close()
        return url
    }

    @Test func importKeepsTransfers() async throws {
        let source = try await makeStore("source", operations: 2)
        try await addTransfer(to: try currentDatabase(of: source))
        let target = try await makeStore("target")

        let preview = try await target.prepareImport(from: try await source.exportDatabase())
        #expect(preview.incoming.movementCount == 3, "Operazioni + trasferimenti")
        #expect(preview.incoming.latestMovementDate == Day(year: 2026, month: 2, day: 1))
        #expect(try await target.performImport(preview) == 3)

        #expect(try await transferCount(in: target) == 1)
        let sourceBalances = try await first(try currentDatabase(of: source).movements.observeBalances())
        let targetBalances = try await first(try currentDatabase(of: target).movements.observeBalances())
        #expect(sourceBalances == targetBalances, "Stessi conti e stessi saldi")
    }

    @Test func importsFileWrittenWithSQL() async throws {
        let target = try await makeStore("target", operations: 1)
        let preview = try await target.prepareImport(from: try makeRawFile(operations: 2))
        #expect(preview.incoming.movementCount == 2)

        #expect(try await target.performImport(preview) == 2)
        #expect(try await count(in: target) == 2)

        // Dopo l'import il database si usa come gli altri: anche i trasferimenti.
        try await addTransfer(to: try currentDatabase(of: target))
        #expect(try await transferCount(in: target) == 1)
    }

    /// Un file con il solo schema v1 si importa e si aggiorna: il conto diventa corrente (MIGLIORIE-GRAFICHE C3).
    @Test func importsV1FileAndMigratesAccounts() async throws {
        let target = try await makeStore("target", operations: 1)
        let preview = try await target.prepareImport(from: try makeRawFile(operations: 1))
        #expect(try await target.performImport(preview) == 1)

        let accounts = try await first(try currentDatabase(of: target).accounts.observeAccounts(includingArchived: true))
        #expect(accounts.map(\.kind) == [.checking])
        #expect(accounts.map(\.color) == [AccountKind.checking.defaultColor])
    }

    @Test func rejectsUnknownAccountKind() async throws {
        // Il CHECK sul tipo c'è nello schema, ma un file manomesso può averlo aggirato.
        let file = try await tamperedExport { db in
            try db.execute(sql: "PRAGMA ignore_check_constraints = ON")
            try db.execute(sql: "UPDATE account SET kind = 'bank'")
        }
        try await expectRejected(file, .corruptedData)
    }

    @Test func rejectsMigrationsOutOfOrder() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'v1'")
        }
        try await expectRejected(file, .unexpectedContent)
    }

    // MARK: Asset (§ 10.4)

    /// Asset con un carico, un acquisto, una vendita e un prezzo inserito a mano.
    func addAssets(to store: DatabaseStore) async throws -> AssetID {
        let database = try currentDatabase(of: store)
        let broker = try await database.accounts.create(name: "Broker", currency: "EUR", initialBalance: 100_000)
        // Giorni diversi: nello stesso giorno l'ordine dipenderebbe dall'istante di creazione.
        let day = try #require(Day(string: "2026-02-01"))
        let nextDay = try #require(Day(string: "2026-02-02"))
        let lastDay = try #require(Day(string: "2026-02-03"))
        let asset = try await database.assets.createAsset(
            AssetDraft(name: "Vanguard FTSE All-World", symbol: "VWCE", kind: .etf),
            in: broker.id,
            firstTrade: AssetTradeDraft(kind: .opening, quantity: 5 * AssetUnits.perUnit, amount: 50_000, date: day)
        )
        try await database.assets.createTrade(
            AssetTradeDraft(kind: .buy, quantity: 5 * AssetUnits.perUnit, amount: 60_000, date: nextDay), for: asset.id
        )
        try await database.assets.createTrade(
            AssetTradeDraft(kind: .sell, quantity: 2 * AssetUnits.perUnit, amount: 26_000, date: lastDay), for: asset.id
        )
        try await database.assets.updatePrice(asset.id, price: 125 * AssetUnits.perUnit, date: lastDay)
        return asset.id
    }

    @Test func importKeepsAssets() async throws {
        let source = try await makeStore("source", operations: 1)
        let assetID = try await addAssets(to: source)
        let target = try await makeStore("target")

        let preview = try await target.prepareImport(from: try await source.exportDatabase())
        #expect(preview.incoming.movementCount == 3, "1 operazione, 1 acquisto, 1 vendita; il carico no")
        _ = try await target.performImport(preview)

        let sourceBalances = try await first(try currentDatabase(of: source).movements.observeBalances())
        let targetBalances = try await first(try currentDatabase(of: target).movements.observeBalances())
        #expect(sourceBalances == targetBalances, "Stessa liquidità e stesso valore degli asset")
        let holding = try #require(try await first(try currentDatabase(of: target).assets.observeHolding(assetID)))
        #expect(holding.position.quantity == 8 * AssetUnits.perUnit)
        #expect(holding.asset.currentPrice == 125 * AssetUnits.perUnit)
    }

    @Test func importKeepsAssetTransfers() async throws {
        let source = try await makeStore("source")
        let assetID = try await addAssets(to: source)
        let database = try currentDatabase(of: source)
        let wallet = try await database.accounts.create(name: "Wallet", currency: "EUR", initialBalance: 0)
        let transfer = try await database.assets.createTransfer(
            AssetTransferDraft(quantity: 3 * AssetUnits.perUnit, date: try #require(Day(string: "2026-02-04"))),
            from: assetID,
            to: .newAsset(in: wallet.id)
        )
        let target = try await makeStore("target")

        let preview = try await target.prepareImport(from: try await source.exportDatabase())
        #expect(preview.incoming.movementCount == 3, "Acquisto, vendita e trasferimento")
        _ = try await target.performImport(preview)

        let imported = try #require(try await first(try currentDatabase(of: target).assets.observeHolding(transfer.toAssetID)))
        #expect(imported.position.quantity == 3 * AssetUnits.perUnit)
        #expect(imported.position.averageCost == 110, "Prezzo medio di carico conservato")
    }

    @Test func rejectsAssetTransferBeyondHoldings() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: "UPDATE asset_transfer SET quantity = quantity * 100")
        } prepare: { store in
            let assetID = try await self.addAssets(to: store)
            let database = try self.currentDatabase(of: store)
            let wallet = try await database.accounts.create(name: "Wallet", currency: "EUR", initialBalance: 0)
            try await database.assets.createTransfer(
                AssetTransferDraft(quantity: AssetUnits.perUnit, date: try #require(Day(string: "2026-02-04"))),
                from: assetID,
                to: .newAsset(in: wallet.id)
            )
        }
        try await expectRejected(file, .corruptedData)
    }

    @Test func rejectsSaleBeyondHoldings() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: "UPDATE asset_trade SET quantity = quantity * 10 WHERE kind = 'sell'")
        } prepare: { store in
            _ = try await self.addAssets(to: store)
        }
        try await expectRejected(file, .corruptedData)
    }

    @Test func rejectsTradeOfMissingAsset() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: "PRAGMA foreign_keys = OFF")
            try db.execute(sql: "UPDATE asset_trade SET asset_id = ? WHERE kind = 'buy'", arguments: [UUID().uuidString])
        } prepare: { store in
            _ = try await self.addAssets(to: store)
        }
        await #expect(throws: DataTransferError.self) {
            _ = try await self.makeStore("target").prepareImport(from: file)
        }
    }

    @Test func rejectsTransferToSameAccount() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: "PRAGMA ignore_check_constraints = ON")
            try db.execute(sql: """
                INSERT INTO transfer (id, amount, currency, date, from_account_id, to_account_id, created_at, updated_at)
                SELECT ?, 100, 'EUR', '2026-02-01', id, id, created_at, updated_at FROM account LIMIT 1
                """, arguments: [UUID().uuidString])
        }
        let target = try await makeStore("target", operations: 1)
        await #expect(throws: DataTransferError.self) {
            _ = try await target.prepareImport(from: file)
        }
        #expect(try await count(in: target) == 1)
    }

    // MARK: Import riuscito

    @Test func importReplacesDataIdentically() async throws {
        let source = try await makeStore("source", operations: 3)
        let target = try await makeStore("target", operations: 1)
        let sourceID = try currentDatabase(of: source).metadata().databaseID
        let generation = target.generation

        let exported = try await source.exportDatabase()
        let preview = try await target.prepareImport(from: exported)
        #expect(preview.incoming.movementCount == 3)
        #expect(preview.current.movementCount == 1)
        #expect(preview.isDifferentDatabase)

        #expect(try await target.performImport(preview) == 3)

        #expect(target.generation == generation + 1)
        #expect(try await count(in: target) == 3)
        #expect(try currentDatabase(of: target).metadata().databaseID == sourceID)
        #expect(!FileManager.default.fileExists(atPath: preview.fileURL.path), "Il file temporaneo va eliminato")
    }

    @Test func prepareDoesNotTouchCurrentData() async throws {
        let source = try await makeStore("source", operations: 3)
        let target = try await makeStore("target", operations: 1)

        let preview = try await target.prepareImport(from: try await source.exportDatabase())
        target.cancelImport(preview)

        #expect(try await count(in: target) == 1)
        #expect(!target.hasBackup)
        #expect(!FileManager.default.fileExists(atPath: preview.fileURL.path))
    }

    @Test func importedDatabaseIsUsable() async throws {
        let source = try await makeStore("source", operations: 1)
        let target = try await makeStore("target")
        _ = try await target.performImport(try await target.prepareImport(from: try await source.exportDatabase()))

        try await add(to: try currentDatabase(of: target), day: 15)
        #expect(try await count(in: target) == 2)
    }

    // MARK: Protezione con password

    @Test func protectedExportContainsNoReadableData() async throws {
        let store = try await makeStore("source", operations: 1)
        let exported = try await store.exportDatabase(password: "una password lunga")
        let data = try Data(contentsOf: exported)

        #expect(EncryptedDatabaseFile.isEncrypted(data))
        #expect(data.range(of: Data("SQLite format 3".utf8)) == nil)
        #expect(data.range(of: Data(DefaultData.accountName.utf8)) == nil)
        #expect(throws: DataTransferError.notADatabase) {
            _ = try DatabaseInspector.validate(fileAt: exported)
        }
        let folder = try FileManager.default.contentsOfDirectory(atPath: exported.deletingLastPathComponent().path)
        #expect(folder == [exported.lastPathComponent], "Nessuna copia in chiaro")
    }

    @Test func protectedFileImportsWithRightPassword() async throws {
        let source = try await makeStore("source", operations: 3)
        let target = try await makeStore("target", operations: 1)
        let exported = try await source.exportDatabase(password: "una password lunga")

        let preview = try await target.prepareImport(from: exported, password: "una password lunga")
        #expect(preview.incoming.movementCount == 3)
        #expect(try await target.performImport(preview) == 3)
        #expect(try await count(in: target) == 3)
    }

    @Test func protectedFileAsksForPassword() async throws {
        let source = try await makeStore("source", operations: 1)
        let target = try await makeStore("target", operations: 1)
        let exported = try await source.exportDatabase(password: "una password lunga")

        await #expect(throws: DataTransferError.passwordRequired) {
            _ = try await target.prepareImport(from: exported)
        }
        await #expect(throws: DataTransferError.wrongPassword) {
            _ = try await target.prepareImport(from: exported, password: "sbagliata")
        }
        #expect(try await count(in: target) == 1)
    }

    @Test func passwordIsIgnoredOnUnprotectedFile() async throws {
        let source = try await makeStore("source", operations: 1)
        let target = try await makeStore("target")
        let exported = try await source.exportDatabase()

        let preview = try await target.prepareImport(from: exported, password: "qualsiasi")
        #expect(preview.incoming.movementCount == 1)
    }

    /// Dopo la decifratura valgono gli stessi controlli: una password giusta non rende affidabile il file.
    @Test func protectedFileStillGoesThroughValidation() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: "CREATE VIEW altra AS SELECT * FROM operation")
        }
        let encrypted = try EncryptedDatabaseFile.encrypt(Data(contentsOf: file), password: "password", iterations: 1000)
        let target = try await makeStore("target", operations: 1)

        await #expect(throws: DataTransferError.unexpectedContent) {
            _ = try await target.prepareImport(from: try writeFile(encrypted), password: "password")
        }
    }

    // MARK: Import rifiutato

    func expectRejected(_ file: URL, _ error: DataTransferError) async throws {
        let target = try await makeStore("target", operations: 1)
        await #expect(throws: error) {
            _ = try await target.prepareImport(from: file)
        }
        #expect(try await count(in: target) == 1, "I dati attuali non si toccano")
    }

    @Test func rejectsFileThatIsNotSQLite() async throws {
        try await expectRejected(try writeFile(Data("non sono un database".utf8)), .notADatabase)
    }

    @Test func rejectsEmptySQLiteWithoutTables() async throws {
        let url = root.appending(path: "empty.homefinances")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: url.path)
        try await queue.write { db in
            try db.execute(sql: "CREATE TABLE altro (id INTEGER)")
        }
        try queue.close()
        try await expectRejected(url, .missingTables)
    }

    @Test func rejectsNewerSchema() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v99')")
        }
        try await expectRejected(file, .newerSchema)
    }

    @Test func rejectsCorruptedFile() async throws {
        let store = try await makeStore("source", operations: 1)
        let exported = try await store.exportDatabase()
        var data = try Data(contentsOf: exported)
        // Si danneggia tutto il contenuto dopo l'intestazione di SQLite (100 byte). Un intervallo fisso
        // dentro la prima pagina non basta: con lo schema della `v3` può cadere in spazio libero.
        for index in 100..<data.count {
            data[index] = 0xFF
        }
        let file = try writeFile(data, name: "corrotto.homefinances")

        let target = try await makeStore("target", operations: 1)
        await #expect(throws: DataTransferError.self) {
            _ = try await target.prepareImport(from: file)
        }
        #expect(try await count(in: target) == 1)
    }

    /// Un trigger nel file eseguirebbe codice a ogni scrittura dell'app.
    @Test func rejectsTriggers() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: """
                CREATE TRIGGER spia AFTER INSERT ON operation
                BEGIN DELETE FROM category; END
                """)
        }
        try await expectRejected(file, .unexpectedContent)
    }

    @Test func rejectsViews() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: "CREATE VIEW altra AS SELECT * FROM operation")
        }
        try await expectRejected(file, .unexpectedContent)
    }

    @Test func rejectsDifferentSchema() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: "ALTER TABLE operation ADD COLUMN extra TEXT")
        }
        try await expectRejected(file, .unexpectedContent)
    }

    @Test func rejectsUnreadableRows() async throws {
        // Il CHECK sul formato della data c'è nello schema, ma un file manomesso può averlo aggirato.
        let file = try await tamperedExport { db in
            try db.execute(sql: "PRAGMA ignore_check_constraints = ON")
            try db.execute(sql: "UPDATE operation SET date = 'domani'")
        }
        try await expectRejected(file, .corruptedData)
    }

    @Test func rejectsMissingForeignKeyTargets() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: "DELETE FROM account")
        }
        try await expectRejected(file, .integrityCheckFailed)
    }

    @Test func rejectsFileMissingDatabaseID() async throws {
        let file = try await tamperedExport { db in
            try db.execute(sql: "DELETE FROM app_metadata WHERE key = 'database_id'")
        }
        try await expectRejected(file, .corruptedData)
    }

    // MARK: Errori e annullamento

    @Test func failureDuringReplacementRestoresBackup() async throws {
        let source = try await makeStore("source", operations: 3)
        let opens = OpenCounter()
        let url = databaseURL("target")
        let target = try await makeStore("target", operations: 1) { fileURL, key in
            opens.count += 1
            // La riapertura dopo la sostituzione fallisce; quella dopo il ripristino riesce.
            if opens.count == 2 {
                throw DataTransferError.databaseUnavailable
            }
            return try AppDatabase.open(at: fileURL, deviceName: "Test", encryptionKey: key)
        }
        let preview = try await target.prepareImport(from: try await source.exportDatabase())

        await #expect(throws: DataTransferError.databaseUnavailable) {
            _ = try await target.performImport(preview)
        }

        #expect(try await count(in: target) == 1, "Nessuna perdita di dati")
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func undoRestoresPreviousData() async throws {
        let source = try await makeStore("source", operations: 3)
        let target = try await makeStore("target", operations: 1)
        #expect(!target.hasBackup)

        _ = try await target.performImport(try await target.prepareImport(from: try await source.exportDatabase()))
        #expect(target.hasBackup)

        let generation = target.generation
        #expect(try await target.undoLastImport() == 1)
        #expect(target.generation == generation + 1)
        #expect(try await count(in: target) == 1)
        #expect(!target.hasBackup, "La copia usata non resta disponibile")

        await #expect(throws: DataTransferError.noBackup) {
            _ = try await target.undoLastImport()
        }
    }

    @Test func keepsOnlyLastThreeBackups() async throws {
        let source = try await makeStore("source", operations: 1)
        let target = try await makeStore("target")

        for _ in 0..<5 {
            _ = try await target.performImport(try await target.prepareImport(from: try await source.exportDatabase()))
        }

        let backups = try FileManager.default.contentsOfDirectory(
            at: databaseURL("target").deletingLastPathComponent().appending(path: "Backups"),
            includingPropertiesForKeys: nil
        )
        #expect(backups.count == 3, "File trovati: \(backups.map(\.lastPathComponent))")
    }

    @Test func backupIsFoundAfterRestart() async throws {
        let source = try await makeStore("source", operations: 1)
        let target = try await makeStore("target")
        _ = try await target.performImport(try await target.prepareImport(from: try await source.exportDatabase()))

        let restarted = DatabaseStore(url: databaseURL("target"), deviceName: "Test")
        #expect(restarted.hasBackup)
    }

    // MARK: Backup di sistema

    /// `URL` tiene in cache gli attributi letti: senza svuotarla si rilegge il valore precedente.
    func isExcluded(_ url: URL) throws -> Bool? {
        var url = url
        url.removeAllCachedResourceValues()
        return try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
    }

    @Test func excludedFromSystemBackupByDefault() async throws {
        let store = try await makeStore("a")
        #expect(!store.isIncludedInSystemBackup)
        #expect(try isExcluded(databaseURL("a").deletingLastPathComponent()) == true)
    }

    /// Una cartella di prima, senza l'attributo, resta inclusa: era la scelta di default di allora.
    @Test func existingFolderKeepsBeingIncluded() async throws {
        let folder = databaseURL("a").deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let store = DatabaseStore(url: databaseURL("a"), deviceName: "Test")
        #expect(store.isIncludedInSystemBackup)
        #expect(try isExcluded(folder) == false)
    }

    @Test func inclusionSurvivesRestartAndErase() async throws {
        let store = try await makeStore("a", operations: 1)
        try store.setIncludedInSystemBackup(true)
        try store.eraseAllData()

        let restarted = DatabaseStore(url: databaseURL("a"), deviceName: "Test")
        #expect(restarted.isIncludedInSystemBackup)
    }

    @Test func excludesAndIncludesTheDatabaseFolder() async throws {
        let store = try await makeStore("a")
        let folder = databaseURL("a").deletingLastPathComponent()

        try store.setIncludedInSystemBackup(false)
        #expect(!store.isIncludedInSystemBackup)
        #expect(try isExcluded(folder) == true)

        try store.setIncludedInSystemBackup(true)
        #expect(store.isIncludedInSystemBackup)
        #expect(try isExcluded(folder) == false)
    }

    @Test func choiceSurvivesRestart() async throws {
        let store = try await makeStore("a")
        try store.setIncludedInSystemBackup(false)

        let restarted = DatabaseStore(url: databaseURL("a"), deviceName: "Test")
        #expect(!restarted.isIncludedInSystemBackup)
    }

    @Test func choiceSurvivesImport() async throws {
        let source = try await makeStore("source", operations: 1)
        let target = try await makeStore("target")
        try target.setIncludedInSystemBackup(false)

        _ = try await target.performImport(try await target.prepareImport(from: try await source.exportDatabase()))

        let restarted = DatabaseStore(url: databaseURL("target"), deviceName: "Test")
        #expect(!restarted.isIncludedInSystemBackup)
    }

    // MARK: Database cifrato (§ 5.7)

    static let key = "x'" + String(repeating: "a5", count: 32) + "'"
    static let otherKey = "x'" + String(repeating: "5a", count: 32) + "'"

    /// Nella cartella del database, copie di sicurezza comprese, niente in chiaro e nessuna copia preparata rimasta.
    func expectOnlyEncryptedFiles(of name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let folder = databaseURL(name).deletingLastPathComponent()
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        for case let file as URL in files {
            #expect(!file.lastPathComponent.hasPrefix("incoming-"), "\(file.lastPathComponent) rimasto", sourceLocation: sourceLocation)
            guard ["sqlite", "homefinances"].contains(file.pathExtension) else { continue }
            #expect(AppDatabase.fileFormat(at: file) == .encrypted, "\(file.lastPathComponent) in chiaro", sourceLocation: sourceLocation)
        }
    }

    @Test func encryptedDatabaseExportsAPlaintextFile() async throws {
        let store = try await makeStore("source", operations: 2, encryptionKey: Self.key)
        let exported = try await store.exportDatabase()

        #expect(AppDatabase.fileFormat(at: exported) == .plaintext, "Il formato di sempre (§ 10.2)")
        let folder = try FileManager.default.contentsOfDirectory(atPath: exported.deletingLastPathComponent().path)
        #expect(folder == [exported.lastPathComponent], "Nessun file di appoggio accanto alla copia")
        let summary = try DatabaseInspector.validate(fileAt: exported)
        #expect(summary.movementCount == 2)
        #expect(summary.lastModifiedBy == "Test")
    }

    @Test func exportDuringWritesOnEncryptedDatabaseIsConsistent() async throws {
        let store = try await makeStore("a", operations: 3, encryptionKey: Self.key)
        let database = try currentDatabase(of: store)

        async let export = store.exportDatabase()
        for day in 4...20 {
            try await add(to: database, day: day)
        }
        let summary = try DatabaseInspector.validate(fileAt: try await export)
        #expect((3...20).contains(summary.movementCount))
    }

    /// Da un dispositivo all'altro: chiavi diverse, stesso file.
    @Test func exportFromEncryptedDatabaseImportsWithAnotherKey() async throws {
        let source = try await makeStore("source", operations: 3, encryptionKey: Self.key)
        try await addTransfer(to: try currentDatabase(of: source))
        let target = try await makeStore("target", operations: 1, encryptionKey: Self.otherKey)

        #expect(try await target.performImport(try await target.prepareImport(from: try await source.exportDatabase())) == 4)
        #expect(try await transferCount(in: target) == 1)
        try expectOnlyEncryptedFiles(of: "target")

        target.close()
        await target.open(encryptionKey: Self.otherKey)
        #expect(try await count(in: target) == 3, "Si riapre con la chiave del dispositivo")
    }

    @Test func protectedExportFromEncryptedDatabaseImports() async throws {
        let source = try await makeStore("source", operations: 3, encryptionKey: Self.key)
        let target = try await makeStore("target", operations: 1, encryptionKey: Self.otherKey)
        let exported = try await source.exportDatabase(password: "una password lunga")
        #expect(EncryptedDatabaseFile.isEncrypted(try Data(contentsOf: exported)))

        let preview = try await target.prepareImport(from: exported, password: "una password lunga")
        #expect(try await target.performImport(preview) == 3)
        try expectOnlyEncryptedFiles(of: "target")
    }

    /// Un file esportato è in chiaro (§ 10.2): importato, diventa cifrato.
    @Test func plaintextFileIsEncryptedOnImport() async throws {
        let target = try await makeStore("target", operations: 1, encryptionKey: Self.key)
        let preview = try await target.prepareImport(from: try makeRawFile(operations: 2))

        #expect(try await target.performImport(preview) == 2)
        #expect(try await count(in: target) == 2)
        try expectOnlyEncryptedFiles(of: "target")
        let bytes = try Data(contentsOf: databaseURL("target"))
        #expect(bytes.range(of: Data(DefaultData.accountName.utf8)) == nil, "Nessun dato leggibile nel file")
    }

    @Test func undoWithEncryptedBackupRestoresPreviousData() async throws {
        let source = try await makeStore("source", operations: 3)
        let target = try await makeStore("target", operations: 1, encryptionKey: Self.key)
        _ = try await target.performImport(try await target.prepareImport(from: try await source.exportDatabase()))
        try expectOnlyEncryptedFiles(of: "target")

        #expect(try await target.undoLastImport() == 1)
        #expect(try await count(in: target) == 1)
        try expectOnlyEncryptedFiles(of: "target")
    }

    @Test func failureDuringReplacementRestoresEncryptedBackup() async throws {
        let source = try await makeStore("source", operations: 3)
        let opens = OpenCounter()
        let target = try await makeStore("target", operations: 1, encryptionKey: Self.key) { fileURL, key in
            opens.count += 1
            // La riapertura dopo la sostituzione fallisce; quella dopo il ripristino riesce.
            if opens.count == 2 {
                throw DataTransferError.databaseUnavailable
            }
            return try AppDatabase.open(at: fileURL, deviceName: "Test", encryptionKey: key)
        }
        let preview = try await target.prepareImport(from: try await source.exportDatabase())

        await #expect(throws: DataTransferError.databaseUnavailable) {
            _ = try await target.performImport(preview)
        }
        #expect(try await count(in: target) == 1, "Nessuna perdita di dati")
        try expectOnlyEncryptedFiles(of: "target")
    }

    @Test func leftoverStagedFilesAreRemovedAtLaunch() async throws {
        _ = try await makeStore("a")
        let leftover = databaseURL("a").deletingLastPathComponent().appending(path: "incoming-\(UUID().uuidString).sqlite")
        FileManager.default.createFile(atPath: leftover.path, contents: Data("a metà".utf8))

        _ = DatabaseStore(url: databaseURL("a"), deviceName: "Test", temporaryDirectory: root.appending(path: "tmp-a"))
        #expect(!FileManager.default.fileExists(atPath: leftover.path))
    }

    // MARK: Apertura

    @Test func retriesAfterFailedOpen() async throws {
        let opens = OpenCounter()
        let store = DatabaseStore(
            url: databaseURL("retry"),
            deviceName: "Test",
            temporaryDirectory: root.appending(path: "tmp-retry"),
            opener: { url, key in
                opens.count += 1
                if opens.count == 1 {
                    throw DataTransferError.databaseUnavailable
                }
                return try AppDatabase.open(at: url, encryptionKey: key)
            }
        )
        guard case .closed = store.state else {
            Issue.record("Lo store non apre nulla prima dello sblocco")
            return
        }
        await store.open(encryptionKey: nil)
        guard case .failed = store.state else {
            Issue.record("La prima apertura doveva fallire")
            return
        }
        #expect(!store.hasExistingData, "Nessun file: nessun dato")

        await store.retryIfNeeded()

        #expect(try currentDatabase(of: store).sqliteVersion().isEmpty == false)
        #expect(!store.hasExistingData, "Database nuovo, senza i dati iniziali")
    }
}

@MainActor
private final class OpenCounter {
    var count = 0
}
