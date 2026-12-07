import Core
import Foundation
import GRDB

/// Controlli su un file da importare (§ 10.4). Il file arriva da fuori e non è affidabile:
/// lo si apre in sola lettura e si accetta solo ciò che l'app stessa avrebbe potuto creare.
enum DatabaseInspector {
    private static let requiredTables = ["account", "category", "operation", "app_metadata", "grdb_migrations"]

    /// Riassunto del file, se è accettabile. Altrimenti lancia un `DataTransferError`.
    static func validate(fileAt url: URL) throws -> DatabaseSummary {
        var configuration = Configuration()
        configuration.readonly = true
        do {
            let queue = try DatabaseQueue(path: url.path, configuration: configuration)
            defer { try? queue.close() }
            return try queue.read { db in
                try checkIntegrity(db)
                try checkStructure(db)
                try checkRows(db)
                return try summary(db)
            }
        } catch let error as DataTransferError {
            throw error
        } catch is DatabaseError {
            throw DataTransferError.notADatabase
        } catch {
            throw DataTransferError.corruptedData
        }
    }

    static func summary(_ db: Database) throws -> DatabaseSummary {
        let rows = try Row.fetchAll(db, sql: "SELECT key, value FROM app_metadata")
        var values: [String: String] = [:]
        for row in rows {
            values[row["key"]] = row["value"] as String
        }
        guard let databaseID = values[MetadataKey.databaseID] else {
            throw DataTransferError.corruptedData
        }
        // Movimenti = operazioni, trasferimenti, acquisti e vendite, trasferimenti di asset (§ 10.4).
        // I carichi di asset già posseduti non sono movimenti.
        let movements = """
            SELECT date FROM operation
            UNION ALL SELECT date FROM transfer
            UNION ALL SELECT date FROM asset_trade WHERE kind IN ('buy', 'sell')
            UNION ALL SELECT date FROM asset_transfer
            """
        let row = try Row.fetchOne(db, sql: "SELECT COUNT(*) AS count, MAX(date) AS latest FROM (\(movements))")
        let latest: String? = row?["latest"]
        return DatabaseSummary(
            databaseID: databaseID,
            lastModifiedAt: try values[MetadataKey.lastModifiedAt].map(Timestamp.date),
            lastModifiedBy: values[MetadataKey.lastModifiedBy],
            movementCount: row?["count"] ?? 0,
            latestMovementDate: latest.flatMap(Day.init(string:))
        )
    }

    private static func checkIntegrity(_ db: Database) throws {
        guard try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok" else {
            throw DataTransferError.integrityCheckFailed
        }
        guard try Row.fetchOne(db, sql: "PRAGMA foreign_key_check") == nil else {
            throw DataTransferError.integrityCheckFailed
        }
    }

    private static func checkStructure(_ db: Database) throws {
        for table in requiredTables {
            guard try db.tableExists(table) else { throw DataTransferError.missingTables }
        }

        // Trigger e viste eseguirebbero codice del file a ogni scrittura o lettura.
        let hasExecutableObjects = try Row.fetchOne(
            db,
            sql: "SELECT 1 FROM sqlite_master WHERE type IN ('trigger', 'view') LIMIT 1"
        ) != nil
        if hasExecutableObjects {
            throw DataTransferError.unexpectedContent
        }

        let applied = Set(try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations"))
        let known = AppDatabase.migrator.migrations
        guard applied.isSubset(of: Set(known)) else {
            throw DataTransferError.newerSchema
        }
        // Le migrazioni si applicano in ordine: un file dell'app ne ha sempre una sequenza iniziale.
        guard let last = known.prefix(applied.count).last, applied == Set(known.prefix(applied.count)) else {
            throw DataTransferError.unexpectedContent
        }

        // Lo schema dev'essere identico a quello che l'app crea con le stesse migrazioni: tabelle o indici in più
        // o in meno farebbero fallire le migrazioni successive dopo l'import.
        if try schema(db) != referenceSchema(upTo: last) {
            throw DataTransferError.unexpectedContent
        }
    }

    /// Ogni riga dev'essere leggibile dall'app: meglio rifiutare il file ora che perdere i dati attuali.
    private static func checkRows(_ db: Database) throws {
        for row in try Row.fetchAll(db, sql: "SELECT * FROM account") {
            _ = try Account(row: row)
        }
        for row in try Row.fetchAll(db, sql: "SELECT * FROM category") {
            _ = try OperationCategory(row: row)
        }
        for row in try Row.fetchAll(db, sql: "SELECT * FROM operation") {
            _ = try FinanceOperation(row: row)
        }
        for row in try Row.fetchAll(db, sql: "SELECT * FROM transfer") {
            let transfer = try AccountTransfer(row: row)
            // Il vincolo c'è nello schema, ma un file manomesso può averlo aggirato.
            guard transfer.fromAccountID != transfer.toAccountID, transfer.amount > 0 else {
                throw DataTransferError.corruptedData
            }
        }
        try checkAssets(db)
    }

    /// Strumenti, prezzi, asset, movimenti e trasferimenti leggibili, con importi e quantità positivi, prezzi non
    /// negativi e, ripercorrendo tutti gli asset insieme, nessuna vendita o trasferimento oltre le quote possedute
    /// (§ 10.4).
    private static func checkAssets(_ db: Database) throws {
        struct Position {
            let accountID: AccountID
            let currency: String
        }
        var instruments: [String: Instrument] = [:]
        for row in try Row.fetchAll(db, sql: "SELECT * FROM instrument") {
            let instrument = try Instrument(row: row)
            instruments[instrument.id.databaseValue] = instrument
        }
        for row in try Row.fetchAll(db, sql: "SELECT * FROM instrument_price") {
            let price = try InstrumentPrice(row: row)
            guard price.price >= 0, instruments[price.instrumentID.databaseValue] != nil else {
                throw DataTransferError.corruptedData
            }
        }
        var assets: [AssetID: Position] = [:]
        for row in try Row.fetchAll(db, sql: "SELECT id, account_id, instrument_id FROM asset") {
            let instrumentID: String = row["instrument_id"]
            guard let instrument = instruments[instrumentID] else { throw DataTransferError.corruptedData }
            assets[try row.entityID("id")] = Position(accountID: try row.entityID("account_id"), currency: instrument.currency)
        }
        let trades = try Row.fetchAll(db, sql: "SELECT * FROM asset_trade").map(AssetTrade.init(row:))
        for trade in trades {
            guard trade.quantity > 0, trade.amount > 0, assets[trade.assetID] != nil else {
                throw DataTransferError.corruptedData
            }
        }
        let transfers = try Row.fetchAll(db, sql: "SELECT * FROM asset_transfer").map(AssetTransfer.init(row:))
        for transfer in transfers {
            guard transfer.quantity > 0, transfer.fromAssetID != transfer.toAssetID,
                  let from = assets[transfer.fromAssetID], let to = assets[transfer.toAssetID],
                  from.accountID != to.accountID, from.currency == to.currency
            else {
                throw DataTransferError.corruptedData
            }
        }
        do {
            _ = try AssetPortfolio(trades: trades, transfers: transfers)
        } catch {
            throw DataTransferError.corruptedData
        }
    }

    private static func schema(_ db: Database) throws -> Set<[String]> {
        let sql = """
            SELECT type, name, sql FROM sqlite_master
            WHERE name NOT LIKE 'sqlite_%' AND name != 'grdb_migrations' AND sql IS NOT NULL
            """
        return Set(try Row.fetchAll(db, sql: sql).map { row in
            [row["type"] as String, row["name"] as String, row["sql"] as String]
        })
    }

    /// Schema di un database nuovo, creato dall'app con le migrazioni fino a `migration` compresa.
    private static func referenceSchema(upTo migration: String) throws -> Set<[String]> {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: migration)
        return try queue.read { db in
            try schema(db)
        }
    }
}
