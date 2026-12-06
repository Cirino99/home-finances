import Core
import Foundation
import GRDB

/// Anagrafica degli strumenti e storico dei prezzi (PIANO-ANAGRAFICA-ASSET § 2.4, § 2.5, § 2.7).
/// Le regole condivise con gli asset, come l'unicità del simbolo e il prezzo dei movimenti,
/// stanno in `GRDBAssetRepository`.
struct GRDBInstrumentRepository: InstrumentRepository {
    let database: AppDatabase

    // MARK: Strumenti

    func createInstrument(_ draft: InstrumentDraft) async throws -> Instrument {
        try draft.validate()
        let now = database.now()
        return try await database.writer.write { [database] db in
            // Quella dell'app (§ 6.1): la valuta del primo conto, come nelle Impostazioni.
            guard let currency = try String.fetchOne(
                db, sql: "SELECT currency FROM account ORDER BY created_at, id LIMIT 1"
            ) else { throw RepositoryError.notFound }
            let id = try GRDBAssetRepository.insertInstrument(draft, currency: currency, now: now, in: db)
            try database.touchMetadata(db, timestamp: Timestamp.string(now))
            guard let instrument = try Self.fetchInstrument(id, in: db) else { throw RepositoryError.notFound }
            return instrument
        }
    }

    func updateInstrument(_ id: InstrumentID, with draft: InstrumentDraft) async throws {
        try draft.validate()
        try await updateRow(database: database) { db, timestamp in
            try GRDBAssetRepository.updateInstrument(id, with: draft, timestamp: timestamp, in: db)
        }
    }

    func setArchived(_ id: InstrumentID, isArchived: Bool) async throws {
        try await setArchivedFlag(id, isArchived: isArchived, table: "instrument", database: database)
    }

    /// Mai usato da una posizione: si cancella, con i suoi prezzi. Altrimenti si archivia.
    func removeInstrument(_ id: InstrumentID) async throws -> RemovalOutcome {
        try await removeRow(
            id,
            table: "instrument",
            usages: ["SELECT 1 FROM asset WHERE instrument_id = :id"],
            database: database
        )
    }

    // MARK: Prezzi

    func setPrice(_ id: InstrumentID, price: Int64, date: Day) async throws {
        guard price >= 0 else { throw AssetDraftError.priceNegative }
        try await updateRow(database: database) { db, timestamp in
            guard try Self.fetchInstrument(id, in: db) != nil else { throw RepositoryError.notFound }
            try GRDBAssetRepository.setManualPrice(id, price: price, date: date, timestamp: timestamp, in: db)
        }
    }

    func deleteManualPrice(_ id: InstrumentID, date: Day) async throws {
        let timestamp = Timestamp.string(database.now())
        try await database.writer.write { [database] db in
            try db.execute(
                sql: "DELETE FROM instrument_price WHERE instrument_id = ? AND date = ? AND source = 'manual'",
                arguments: [id.databaseValue, date.string]
            )
            guard db.changesCount > 0 else { throw RepositoryError.notFound }
            // Se quel giorno ha acquisti o vendite, torna il loro prezzo.
            try GRDBAssetRepository.refreshTradePrice(of: id, on: date, timestamp: timestamp, in: db)
            try database.touchMetadata(db, timestamp: timestamp)
        }
    }

    // MARK: Letture reattive

    func observeInstruments(includingArchived: Bool) -> AsyncThrowingStream<[InstrumentSummary], any Error> {
        database.observe { db in
            try Self.fetchSummaries(where: includingArchived ? nil : "i.is_archived = 0", in: db)
        }
    }

    func observeInstrument(_ id: InstrumentID) -> AsyncThrowingStream<InstrumentSummary?, any Error> {
        database.observe { db in
            try Self.fetchSummaries(where: "i.id = ?", arguments: [id.databaseValue], in: db).first
        }
    }

    func observePrices(_ id: InstrumentID) -> AsyncThrowingStream<[InstrumentPrice], any Error> {
        database.observe { db in
            try Row.fetchAll(
                db,
                sql: "SELECT * FROM instrument_price WHERE instrument_id = ? ORDER BY date DESC",
                arguments: [id.databaseValue]
            ).map(InstrumentPrice.init(row:))
        }
    }

    func observePositions(_ id: InstrumentID) -> AsyncThrowingStream<[AssetHolding], any Error> {
        database.observe { db in
            try GRDBAssetRepository.fetchHoldings(where: ["s.instrument_id = ?"], arguments: [id.databaseValue], in: db)
        }
    }

    // MARK: Supporto

    static func fetchInstrument(_ id: InstrumentID, in db: Database) throws -> Instrument? {
        try Row.fetchOne(db, sql: "SELECT * FROM instrument WHERE id = ?", arguments: [id.databaseValue])
            .map(Instrument.init(row:))
    }

    /// Strumenti in ordine di nome, ognuno con l'ultimo prezzo e le posizioni di tutti i conti messe insieme.
    private static func fetchSummaries(
        where condition: String?,
        arguments: StatementArguments = StatementArguments(),
        in db: Database
    ) throws -> [InstrumentSummary] {
        var sql = "SELECT i.* FROM instrument i"
        if let condition {
            sql += " WHERE " + condition
        }
        sql += " ORDER BY i.name COLLATE NOCASE, i.created_at"
        let instruments = try Row.fetchAll(db, sql: sql, arguments: arguments).map(Instrument.init(row:))
        guard !instruments.isEmpty else { return [] }

        let latestPrices = try Row.fetchAll(db, sql: """
            SELECT p.* FROM instrument_price p
            WHERE p.date = (SELECT MAX(date) FROM instrument_price WHERE instrument_id = p.instrument_id)
            """).map(InstrumentPrice.init(row:))
        let priceOf = Dictionary(latestPrices.map { ($0.instrumentID, $0) }, uniquingKeysWith: { first, _ in first })

        // Tutti i movimenti insieme: un trasferimento porta il costo da una posizione all'altra.
        let portfolio = try AssetPortfolio(
            trades: try GRDBAssetRepository.allTrades(in: db),
            transfers: try GRDBAssetRepository.allTransfers(in: db)
        )
        var positionsOf: [InstrumentID: [AssetPosition]] = [:]
        for row in try Row.fetchAll(db, sql: "SELECT id, instrument_id FROM asset") {
            let asset: AssetID = try row.entityID("id")
            let instrument: InstrumentID = try row.entityID("instrument_id")
            positionsOf[instrument, default: []].append(portfolio.position(of: asset))
        }
        return instruments.map { instrument in
            InstrumentSummary(
                instrument: instrument,
                currentPrice: priceOf[instrument.id],
                positions: positionsOf[instrument.id] ?? []
            )
        }
    }
}
