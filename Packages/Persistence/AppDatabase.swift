import Core
import Foundation
import GRDB

/// Punto unico di apertura del database (§ 5.6).
///
/// Nessun altro modulo crea connessioni o conosce il percorso del file:
/// quando arriverà SQLCipher, basterà cambiare questo tipo.
public final class AppDatabase: Sendable {
    /// Nome del file nella cartella dell'app (§ 5.5).
    public static let fileName = "homefinances.sqlite"

    let writer: any DatabaseWriter
    let now: @Sendable () -> Date
    /// Nome del dispositivo, per `last_modified_by`.
    let deviceName: String

    private init(writer: any DatabaseWriter, deviceName: String, now: @escaping @Sendable () -> Date) throws {
        self.writer = writer
        self.deviceName = deviceName
        self.now = now
        try Self.migrator.migrate(writer)
    }

    /// Apre (o crea) il database su file, in modalità WAL tramite `DatabasePool`.
    ///
    /// Con `encryptionKey` il file è cifrato con SQLCipher (§ 5.7): la chiave è quella grezza, nel formato `x'…'`.
    /// Senza, il file è in chiaro: succede solo nei test.
    public static func open(
        at url: URL,
        configuration: Configuration = Configuration(),
        deviceName: String = "",
        encryptionKey: String? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) throws -> AppDatabase {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var configuration = configuration
        if let encryptionKey {
            configuration.prepareDatabase { db in
                try db.usePassphrase(encryptionKey)
                // Con il SQLite di sistema la chiave verrebbe ignorata senza errori: meglio fermarsi.
                guard try String.fetchOne(db, sql: "PRAGMA cipher_version") != nil else {
                    throw PersistenceError.encryptionUnavailable
                }
            }
        }
        let pool = try DatabasePool(path: url.path, configuration: configuration)
        return try AppDatabase(writer: pool, deviceName: deviceName, now: now)
    }

    /// Com'è il file, senza aprirlo: un database in chiaro inizia con l'intestazione di SQLite,
    /// uno cifrato da SQLCipher no.
    public static func fileFormat(at url: URL) -> DatabaseFileFormat {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .missing }
        defer { try? handle.close() }
        let header = (try? handle.read(upToCount: sqliteHeader.count)) ?? Data()
        if header.isEmpty { return .missing }
        return header == sqliteHeader ? .plaintext : .encrypted
    }

    private static let sqliteHeader = Data("SQLite format 3\0".utf8)

    /// `true` se il file in chiaro contiene i dati iniziali; lo legge senza tenerlo aperto.
    /// Se non si riesce a leggerlo si assume di sì: è il caso più prudente (§ 5.5).
    static func plaintextFileIsSeeded(at url: URL) -> Bool {
        var configuration = Configuration()
        configuration.readonly = true
        guard let queue = try? DatabaseQueue(path: url.path, configuration: configuration) else { return true }
        defer { try? queue.close() }
        return (try? queue.read { try hasSeedData($0) }) ?? true
    }

    /// Database in memoria, per test e anteprime.
    public static func inMemory(
        configuration: Configuration = Configuration(),
        deviceName: String = "",
        now: @escaping @Sendable () -> Date = { Date() }
    ) throws -> AppDatabase {
        try AppDatabase(writer: DatabaseQueue(configuration: configuration), deviceName: deviceName, now: now)
    }

    /// `Application Support/<bundle-id>/homefinances.sqlite`.
    public static func defaultURL(bundleIdentifier: String) throws -> URL {
        try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: bundleIdentifier, directoryHint: .isDirectory)
            .appending(path: fileName, directoryHint: .notDirectory)
    }

    /// Versione di SQLite in uso, per la diagnostica.
    public func sqliteVersion() throws -> String {
        try writer.read { db in
            try String.fetchOne(db, sql: "SELECT sqlite_version()") ?? "?"
        }
    }

    // MARK: Repository

    public var operations: any OperationRepository {
        GRDBOperationRepository(database: self)
    }

    public var categories: any CategoryRepository {
        GRDBCategoryRepository(database: self)
    }

    public var accounts: any AccountRepository {
        GRDBAccountRepository(database: self)
    }

    public var transfers: any TransferRepository {
        GRDBTransferRepository(database: self)
    }

    public var movements: any MovementRepository {
        GRDBMovementRepository(database: self)
    }

    public var assets: any AssetRepository {
        GRDBAssetRepository(database: self)
    }

    /// Anagrafica degli strumenti e storico dei prezzi (PIANO-ANAGRAFICA-ASSET).
    public var instruments: any InstrumentRepository {
        GRDBInstrumentRepository(database: self)
    }

    // MARK: Dati iniziali

    /// `true` se il database contiene già dati: distingue un'installazione nuova
    /// da un ripristino da backup senza PIN (§ 5.5).
    public func isSeeded() throws -> Bool {
        try writer.read { db in
            try Self.hasSeedData(db)
        }
    }

    /// Un dato apposito e non i conti, che l'utente può cambiare. Controlla anche i conti
    /// per i database creati prima che esistesse questa chiave.
    private static func hasSeedData(_ db: Database) throws -> Bool {
        let hasKey = try Row.fetchOne(
            db,
            sql: "SELECT 1 FROM app_metadata WHERE key = ?",
            arguments: [MetadataKey.seededAt]
        ) != nil
        return try hasKey || Row.fetchOne(db, sql: "SELECT 1 FROM account LIMIT 1") != nil
    }

    /// Inserisce il conto e le categorie di default (§ 6.2). Non fa nulla se ci sono già.
    public func seedIfNeeded(currency: String) async throws {
        guard currency.count == 3, currency.allSatisfy({ $0.isASCII && $0.isUppercase }) else {
            throw PersistenceError.invalidCurrency(currency)
        }
        let timestamp = Timestamp.string(now())
        try await writer.write { [self] db in
            guard try !Self.hasSeedData(db) else { return }

            try db.execute(
                sql: "INSERT INTO app_metadata (key, value) VALUES (?, ?)",
                arguments: [MetadataKey.seededAt, timestamp]
            )
            try db.execute(
                sql: """
                    INSERT INTO account (id, name, currency, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [UUID().uuidString, DefaultData.accountName, currency, timestamp, timestamp]
            )
            for (index, category) in DefaultData.categories.enumerated() {
                try db.execute(
                    sql: """
                        INSERT INTO category (id, name, kind, symbol, color, sort_order, created_at, updated_at)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        UUID().uuidString, category.name, category.kind.rawValue, category.symbol,
                        category.color.rawValue, index, timestamp, timestamp,
                    ]
                )
            }
            try touchMetadata(db, timestamp: timestamp)
        }
    }

    // MARK: Metadati

    public struct Metadata: Equatable, Sendable {
        public let databaseID: String
        public let lastModifiedAt: Date?
        public let lastModifiedBy: String?
    }

    public func metadata() throws -> Metadata {
        try writer.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT key, value FROM app_metadata")
            var values: [String: String] = [:]
            for row in rows {
                values[row["key"]] = row["value"] as String
            }
            guard let databaseID = values[MetadataKey.databaseID] else {
                throw PersistenceError.corruptedValue(column: MetadataKey.databaseID)
            }
            return Metadata(
                databaseID: databaseID,
                lastModifiedAt: try values[MetadataKey.lastModifiedAt].map(Timestamp.date),
                lastModifiedBy: values[MetadataKey.lastModifiedBy]
            )
        }
    }

    /// Da chiamare nella stessa transazione di ogni scrittura su account, category, operation, transfer,
    /// asset e asset_trade (§ 6.2).
    func touchMetadata(_ db: Database, timestamp: String) throws {
        try db.execute(
            sql: "INSERT OR REPLACE INTO app_metadata (key, value) VALUES (?, ?), (?, ?)",
            arguments: [MetadataKey.lastModifiedAt, timestamp, MetadataKey.lastModifiedBy, deviceName]
        )
    }

    // MARK: Letture reattive

    /// Emette subito il valore attuale e poi ogni cambiamento delle tabelle lette da `fetch` (§ 6.3).
    func observe<Value: Equatable & Sendable>(
        _ fetch: @escaping @Sendable (Database) throws -> Value
    ) -> AsyncThrowingStream<Value, any Error> {
        AsyncThrowingStream { continuation in
            let cancellable = ValueObservation
                .tracking(fetch)
                .removeDuplicates()
                .start(
                    in: writer,
                    scheduling: .async(onQueue: DispatchQueue(label: "HomeFinances.observation")),
                    onError: { continuation.finish(throwing: $0) },
                    onChange: { continuation.yield($0) }
                )
            continuation.onTermination = { _ in cancellable.cancel() }
        }
    }

    // MARK: Migrazioni

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        #if DEBUG
        // Solo durante lo sviluppo: se lo schema cambia, il database di prova si cancella.
        // Da togliere prima del rilascio (PIANO-CONSOLIDAMENTO-DB, decisione 6; SPECIFICHE § 12).
        migrator.eraseDatabaseOnSchemaChange = true
        #endif

        // Schema iniziale (§ 6.2), consolidato prima del rilascio (PIANO-CONSOLIDAMENTO-DB.md): le migrazioni dello
        // sviluppo sono diventate questa sola. Da qui in poi una migrazione rilasciata non si modifica mai:
        // i cambiamenti arrivano con una migrazione nuova.
        migrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE account (
                    id               TEXT PRIMARY KEY NOT NULL,
                    name             TEXT NOT NULL,
                    currency         TEXT NOT NULL,
                    initial_balance  INTEGER NOT NULL DEFAULT 0,
                    is_archived      INTEGER NOT NULL DEFAULT 0,
                    sort_order       INTEGER NOT NULL DEFAULT 0,
                    created_at       TEXT NOT NULL,
                    updated_at       TEXT NOT NULL,
                    UNIQUE (name COLLATE NOCASE)
                );

                CREATE TABLE category (
                    id           TEXT PRIMARY KEY NOT NULL,
                    name         TEXT NOT NULL,
                    kind         TEXT NOT NULL CHECK (kind IN ('income','expense')),
                    symbol       TEXT NOT NULL,
                    color        TEXT NOT NULL,
                    is_archived  INTEGER NOT NULL DEFAULT 0,
                    sort_order   INTEGER NOT NULL DEFAULT 0,
                    created_at   TEXT NOT NULL,
                    updated_at   TEXT NOT NULL,
                    UNIQUE (name COLLATE NOCASE, kind)
                );

                CREATE TABLE operation (
                    id           TEXT PRIMARY KEY NOT NULL,
                    kind         TEXT NOT NULL CHECK (kind IN ('income','expense')),
                    amount       INTEGER NOT NULL CHECK (amount > 0),
                    currency     TEXT NOT NULL,
                    date         TEXT NOT NULL CHECK (date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
                    account_id   TEXT NOT NULL REFERENCES account(id) ON DELETE RESTRICT,
                    category_id  TEXT NOT NULL REFERENCES category(id) ON DELETE RESTRICT,
                    note         TEXT,
                    created_at   TEXT NOT NULL,
                    updated_at   TEXT NOT NULL
                );

                CREATE INDEX idx_operation_date     ON operation(date DESC, created_at DESC);
                CREATE INDEX idx_operation_category ON operation(category_id);
                -- Di copertura: i saldi per conto si sommano leggendo solo l'indice.
                CREATE INDEX idx_operation_balance  ON operation(account_id, kind, amount);

                CREATE TABLE app_metadata (
                    key    TEXT PRIMARY KEY NOT NULL,
                    value  TEXT NOT NULL
                );

                -- Trasferimenti tra conti: non sono entrate né uscite, quindi una tabella propria.
                CREATE TABLE transfer (
                    id               TEXT PRIMARY KEY NOT NULL,
                    amount           INTEGER NOT NULL CHECK (amount > 0),
                    currency         TEXT NOT NULL,
                    date             TEXT NOT NULL CHECK (date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
                    from_account_id  TEXT NOT NULL REFERENCES account(id) ON DELETE RESTRICT,
                    to_account_id    TEXT NOT NULL REFERENCES account(id) ON DELETE RESTRICT,
                    note             TEXT,
                    created_at       TEXT NOT NULL,
                    updated_at       TEXT NOT NULL,
                    CHECK (from_account_id <> to_account_id)
                );

                CREATE INDEX idx_transfer_date ON transfer(date DESC, created_at DESC);
                CREATE INDEX idx_transfer_from ON transfer(from_account_id);
                CREATE INDEX idx_transfer_to   ON transfer(to_account_id);

                -- Anagrafica degli strumenti (PIANO-ANAGRAFICA-ASSET.md): nome e simbolo obbligatori e unici insieme.
                CREATE TABLE instrument (
                    id           TEXT PRIMARY KEY NOT NULL,
                    name         TEXT NOT NULL,
                    symbol       TEXT NOT NULL,
                    kind         TEXT NOT NULL CHECK (kind IN ('stock','etf','bond','crypto','commodity','other')),
                    currency     TEXT NOT NULL,
                    is_archived  INTEGER NOT NULL DEFAULT 0,
                    created_at   TEXT NOT NULL,
                    updated_at   TEXT NOT NULL,
                    UNIQUE (symbol COLLATE NOCASE, name COLLATE NOCASE)
                );

                -- Storico dei prezzi: uno per giorno; quantità e prezzi con 8 decimali, importi in centesimi.
                CREATE TABLE instrument_price (
                    instrument_id  TEXT NOT NULL REFERENCES instrument(id) ON DELETE CASCADE,
                    date           TEXT NOT NULL CHECK (date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
                    price          INTEGER NOT NULL CHECK (price >= 0),
                    source         TEXT NOT NULL CHECK (source IN ('manual','trade')),
                    updated_at     TEXT NOT NULL,
                    PRIMARY KEY (instrument_id, date)
                );

                -- La posizione di uno strumento in un conto: al massimo una per conto.
                CREATE TABLE asset (
                    id             TEXT PRIMARY KEY NOT NULL,
                    account_id     TEXT NOT NULL REFERENCES account(id) ON DELETE RESTRICT,
                    instrument_id  TEXT NOT NULL REFERENCES instrument(id) ON DELETE RESTRICT,
                    is_archived    INTEGER NOT NULL DEFAULT 0,
                    sort_order     INTEGER NOT NULL DEFAULT 0,
                    created_at     TEXT NOT NULL,
                    updated_at     TEXT NOT NULL,
                    UNIQUE (account_id, instrument_id)
                );

                CREATE INDEX idx_asset_instrument ON asset(instrument_id);

                CREATE TABLE asset_trade (
                    id          TEXT PRIMARY KEY NOT NULL,
                    asset_id    TEXT NOT NULL REFERENCES asset(id) ON DELETE RESTRICT,
                    kind        TEXT NOT NULL CHECK (kind IN ('buy','sell','opening')),
                    quantity    INTEGER NOT NULL CHECK (quantity > 0),
                    amount      INTEGER NOT NULL CHECK (amount > 0),
                    date        TEXT NOT NULL CHECK (date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
                    note        TEXT,
                    created_at  TEXT NOT NULL,
                    updated_at  TEXT NOT NULL
                );

                CREATE INDEX idx_asset_trade_asset ON asset_trade(asset_id, date, created_at);
                CREATE INDEX idx_asset_trade_date  ON asset_trade(date DESC, created_at DESC);

                -- Trasferimenti di quote tra conti: il costo che si sposta non si salva, si ricava dai movimenti.
                CREATE TABLE asset_transfer (
                    id             TEXT PRIMARY KEY NOT NULL,
                    from_asset_id  TEXT NOT NULL REFERENCES asset(id) ON DELETE RESTRICT,
                    to_asset_id    TEXT NOT NULL REFERENCES asset(id) ON DELETE RESTRICT,
                    quantity       INTEGER NOT NULL CHECK (quantity > 0),
                    date           TEXT NOT NULL CHECK (date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
                    note           TEXT,
                    created_at     TEXT NOT NULL,
                    updated_at     TEXT NOT NULL,
                    CHECK (from_asset_id <> to_asset_id)
                );

                CREATE INDEX idx_asset_transfer_from ON asset_transfer(from_asset_id);
                CREATE INDEX idx_asset_transfer_to   ON asset_transfer(to_asset_id);
                CREATE INDEX idx_asset_transfer_date ON asset_transfer(date DESC, created_at DESC);
                """)
            try db.execute(
                sql: "INSERT INTO app_metadata (key, value) VALUES (?, ?)",
                arguments: [MetadataKey.databaseID, UUID().uuidString]
            )
        }

        // Tipo e colore del conto (MIGLIORIE-GRAFICHE C3). I conti con almeno un asset, anche chiuso, diventano
        // Broker; gli altri restano correnti. Il colore è quello del tipo (`AccountKind.defaultColor`).
        migrator.registerMigration("v2") { db in
            try db.execute(sql: """
                ALTER TABLE account ADD COLUMN kind TEXT NOT NULL DEFAULT 'checking'
                    CHECK (kind IN ('checking','savings','cash','card','broker','other'));
                ALTER TABLE account ADD COLUMN color TEXT NOT NULL DEFAULT 'blue';
                UPDATE account SET kind = 'broker', color = 'orange'
                WHERE id IN (SELECT account_id FROM asset);
                """)
        }
        return migrator
    }
}

public enum PersistenceError: Error, Equatable {
    case invalidCurrency(String)
    case corruptedValue(column: String)
    /// GRDB non è collegato a SQLCipher: il database non sarebbe cifrato.
    case encryptionUnavailable
    /// Il database è cifrato e manca la chiave: serve sbloccare con il PIN.
    case keyRequired
    /// Il database è cifrato, ma non con la chiave di questo dispositivo: di solito arriva dal backup
    /// di un altro dispositivo, dove la chiave è rimasta (§ 5.7). Un file danneggiato dà lo stesso errore.
    case keyMismatch
}

/// Com'è il file del database, visto senza aprirlo.
public enum DatabaseFileFormat: Equatable, Sendable {
    case missing
    /// Un file esportato (§ 10.2), o il database di un test.
    case plaintext
    case encrypted
}

enum MetadataKey {
    static let databaseID = "database_id"
    static let lastModifiedAt = "last_modified_at"
    static let lastModifiedBy = "last_modified_by"
    static let seededAt = "seeded_at"
}

/// Timestamp tecnici: ISO 8601 in UTC (§ 6.1).
enum Timestamp {
    private static let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static func string(_ date: Date) -> String {
        style.format(date)
    }

    static func date(_ string: String) throws -> Date {
        try style.parse(string)
    }
}
