import Core
import Foundation
import GRDB

/// Asset nei conti e i loro movimenti (§ 6.2, § 8.9).
///
/// Ogni scrittura di un movimento o di un trasferimento ricontrolla la storia di tutti gli asset nella stessa
/// transazione: un acquisto non supera la liquidità del conto, e nessuna vendita o trasferimento le quote
/// possedute in quel momento. I trasferimenti legano gli asset tra loro: il ripercorso è unico (`AssetPortfolio`).
struct GRDBAssetRepository: AssetRepository {
    let database: AppDatabase

    // MARK: Asset

    func createAsset(_ draft: AssetDraft, in account: AccountID, firstTrade: AssetTradeDraft?) async throws -> Asset {
        try draft.validate()
        try firstTrade?.validate()
        let now = database.now()
        let timestamp = Timestamp.string(now)
        return try await database.writer.write { [database] db in
            guard let currency = try Self.currency(of: account, in: db) else { throw RepositoryError.notFound }
            var asset = try Self.insertAsset(
                name: draft.normalizedName, symbol: draft.normalizedSymbol, kind: draft.kind,
                currency: currency, price: nil, priceDate: nil, in: account, now: now, db: db
            )
            if let firstTrade {
                // Se il movimento non è valido, la transazione si annulla e l'asset non resta.
                _ = try Self.insertTrade(firstTrade, for: asset, now: now, in: db)
                asset = try Self.fetchAsset(asset.id, in: db) ?? asset
            }
            try database.touchMetadata(db, timestamp: timestamp)
            return asset
        }
    }

    func updateAsset(_ id: AssetID, with draft: AssetDraft) async throws {
        try draft.validate()
        try await updateRow(database: database) { db, timestamp in
            try db.execute(
                sql: "UPDATE asset SET name = ?, symbol = ?, kind = ?, updated_at = ? WHERE id = ?",
                arguments: [draft.normalizedName, draft.normalizedSymbol, draft.kind.rawValue, timestamp, id.databaseValue]
            )
        }
    }

    func updatePrice(_ id: AssetID, price: Int64, date: Day) async throws {
        guard price >= 0 else { throw AssetDraftError.priceNegative }
        try await updateRow(database: database) { db, timestamp in
            try db.execute(
                sql: "UPDATE asset SET current_price = ?, current_price_date = ?, updated_at = ? WHERE id = ?",
                arguments: [price, date.string, timestamp, id.databaseValue]
            )
        }
    }

    func setArchived(_ id: AssetID, isArchived: Bool) async throws {
        try await setArchivedFlag(id, isArchived: isArchived, table: "asset", database: database)
    }

    func remove(_ id: AssetID) async throws -> RemovalOutcome {
        try await removeRow(
            id,
            table: "asset",
            usages: [
                "SELECT 1 FROM asset_trade WHERE asset_id = :id",
                "SELECT 1 FROM asset_transfer WHERE from_asset_id = :id OR to_asset_id = :id",
            ],
            database: database
        )
    }

    // MARK: Movimenti

    func createTrade(_ draft: AssetTradeDraft, for assetID: AssetID) async throws -> AssetTrade {
        try draft.validate()
        let now = database.now()
        return try await database.writer.write { [database] db in
            guard let asset = try Self.fetchAsset(assetID, in: db) else { throw RepositoryError.notFound }
            let trade = try Self.insertTrade(draft, for: asset, now: now, in: db)
            try database.touchMetadata(db, timestamp: Timestamp.string(now))
            return trade
        }
    }

    func updateTrade(_ id: AssetTradeID, with draft: AssetTradeDraft) async throws -> AssetTrade {
        try draft.validate()
        let now = database.now()
        let timestamp = Timestamp.string(now)
        return try await database.writer.write { [database] db in
            guard let existing = try Self.fetchTrade(id, in: db),
                  let asset = try Self.fetchAsset(existing.assetID, in: db)
            else { throw RepositoryError.notFound }
            let updated = AssetTrade(
                id: id,
                assetID: asset.id,
                kind: draft.kind,
                quantity: draft.quantity,
                amount: draft.amount,
                date: draft.date,
                note: draft.normalizedNote,
                createdAt: existing.createdAt,
                updatedAt: now
            )
            try Self.check(updated, replacing: existing, asset: asset, in: db)
            try db.execute(
                sql: """
                    UPDATE asset_trade SET kind = ?, quantity = ?, amount = ?, date = ?, note = ?, updated_at = ?
                    WHERE id = ?
                    """,
                arguments: [
                    draft.kind.rawValue, draft.quantity, draft.amount, draft.date.string, draft.normalizedNote,
                    timestamp, id.databaseValue,
                ]
            )
            try Self.updatePrice(of: asset, after: updated, timestamp: timestamp, in: db)
            try database.touchMetadata(db, timestamp: timestamp)
            return updated
        }
    }

    func deleteTrade(_ id: AssetTradeID) async throws {
        let timestamp = Timestamp.string(database.now())
        try await database.writer.write { [database] db in
            guard try Self.fetchTrade(id, in: db) != nil else { throw RepositoryError.notFound }
            // Senza quel movimento, vendite e trasferimenti successivi devono restare coperti (§ 6.2).
            _ = try AssetPortfolio(
                trades: try Self.allTrades(in: db).filter { $0.id != id },
                transfers: try Self.allTransfers(in: db)
            )
            try db.execute(sql: "DELETE FROM asset_trade WHERE id = ?", arguments: [id.databaseValue])
            try database.touchMetadata(db, timestamp: timestamp)
        }
    }

    // MARK: Letture reattive

    func observeHoldings(account: AccountID, includingArchived: Bool) -> AsyncThrowingStream<[AssetHolding], any Error> {
        database.observe { db in
            var conditions = ["s.account_id = ?"]
            if !includingArchived {
                conditions.append("s.is_archived = 0")
            }
            return try Self.fetchHoldings(where: conditions, arguments: [account.databaseValue], in: db)
        }
    }

    func observeHolding(_ id: AssetID) -> AsyncThrowingStream<AssetHolding?, any Error> {
        database.observe { db in
            try Self.fetchHoldings(where: ["s.id = ?"], arguments: [id.databaseValue], in: db).first
        }
    }

    func observeTrades(asset: AssetID) -> AsyncThrowingStream<[AssetTradeListItem], any Error> {
        database.observe { db in
            try Row.fetchAll(
                db,
                sql: "\(Self.tradeItemSelect) WHERE t.asset_id = ? ORDER BY t.date DESC, t.created_at DESC, t.id DESC",
                arguments: [asset.databaseValue]
            ).map(AssetTradeListItem.init(row:))
        }
    }

    func observeTrade(_ id: AssetTradeID) -> AsyncThrowingStream<AssetTradeListItem?, any Error> {
        database.observe { db in
            try Row.fetchOne(db, sql: "\(Self.tradeItemSelect) WHERE t.id = ?", arguments: [id.databaseValue])
                .map(AssetTradeListItem.init(row:))
        }
    }

    // MARK: Trasferimenti

    func createTransfer(
        _ draft: AssetTransferDraft,
        from assetID: AssetID,
        to destination: AssetTransferDestination
    ) async throws -> AssetTransfer {
        try draft.validate()
        let now = database.now()
        let timestamp = Timestamp.string(now)
        return try await database.writer.write { [database] db in
            guard let source = try Self.fetchAsset(assetID, in: db) else { throw RepositoryError.notFound }
            let target: Asset
            switch destination {
            case .existing(let id):
                guard let found = try Self.fetchAsset(id, in: db) else { throw RepositoryError.notFound }
                // Come per gli acquisti: su un asset archiviato non arriva nulla.
                guard !found.isArchived else { throw AssetTradeError.assetArchived }
                target = found
            case .newAsset(let account):
                guard let currency = try Self.currency(of: account, in: db) else { throw RepositoryError.notFound }
                guard account != source.accountID else { throw AssetTransferError.sameAccount }
                guard currency == source.currency else { throw AssetTransferError.currencyMismatch }
                // Copia dell'origine, prezzo attuale compreso: è lo stesso strumento (PIANO-ASSET § 5.1).
                target = try Self.insertAsset(
                    name: source.name, symbol: source.symbol, kind: source.kind, currency: currency,
                    price: source.currentPrice, priceDate: source.currentPriceDate, in: account, now: now, db: db
                )
            }
            guard target.accountID != source.accountID else { throw AssetTransferError.sameAccount }
            guard target.currency == source.currency else { throw AssetTransferError.currencyMismatch }

            let transfer = AssetTransfer(
                id: AssetTransferID(),
                fromAssetID: source.id,
                toAssetID: target.id,
                quantity: draft.quantity,
                date: draft.date,
                note: draft.normalizedNote,
                createdAt: now,
                updatedAt: now
            )
            try Self.checkPortfolio(with: transfer, in: db)
            try db.execute(
                sql: """
                    INSERT INTO asset_transfer (id, from_asset_id, to_asset_id, quantity, date, note, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    transfer.id.databaseValue, source.id.databaseValue, target.id.databaseValue, transfer.quantity,
                    transfer.date.string, transfer.note, timestamp, timestamp,
                ]
            )
            try database.touchMetadata(db, timestamp: timestamp)
            return transfer
        }
    }

    func updateTransfer(_ id: AssetTransferID, with draft: AssetTransferDraft) async throws -> AssetTransfer {
        try draft.validate()
        let now = database.now()
        let timestamp = Timestamp.string(now)
        return try await database.writer.write { [database] db in
            guard let existing = try Self.fetchTransfer(id, in: db) else { throw RepositoryError.notFound }
            let updated = AssetTransfer(
                id: id,
                fromAssetID: existing.fromAssetID,
                toAssetID: existing.toAssetID,
                quantity: draft.quantity,
                date: draft.date,
                note: draft.normalizedNote,
                createdAt: existing.createdAt,
                updatedAt: now
            )
            try Self.checkPortfolio(with: updated, in: db)
            try db.execute(
                sql: "UPDATE asset_transfer SET quantity = ?, date = ?, note = ?, updated_at = ? WHERE id = ?",
                arguments: [draft.quantity, draft.date.string, draft.normalizedNote, timestamp, id.databaseValue]
            )
            try database.touchMetadata(db, timestamp: timestamp)
            return updated
        }
    }

    func deleteTransfer(_ id: AssetTransferID) async throws {
        let timestamp = Timestamp.string(database.now())
        try await database.writer.write { [database] db in
            guard try Self.fetchTransfer(id, in: db) != nil else { throw RepositoryError.notFound }
            // Senza il trasferimento, la destinazione non deve aver venduto o spostato quote che non ha più.
            _ = try AssetPortfolio(
                trades: try Self.allTrades(in: db),
                transfers: try Self.allTransfers(in: db).filter { $0.id != id }
            )
            try db.execute(sql: "DELETE FROM asset_transfer WHERE id = ?", arguments: [id.databaseValue])
            try database.touchMetadata(db, timestamp: timestamp)
        }
    }

    func observeTransfers(asset: AssetID) -> AsyncThrowingStream<[AssetTransferListItem], any Error> {
        database.observe { db in
            try Row.fetchAll(
                db,
                sql: """
                    \(Self.transferItemSelect) WHERE x.from_asset_id = ? OR x.to_asset_id = ?
                    ORDER BY x.date DESC, x.created_at DESC, x.id DESC
                    """,
                arguments: [asset.databaseValue, asset.databaseValue]
            ).map { try AssetTransferListItem(row: $0) }
        }
    }

    func observeTransfer(_ id: AssetTransferID) -> AsyncThrowingStream<AssetTransferListItem?, any Error> {
        database.observe { db in
            try Row.fetchOne(db, sql: "\(Self.transferItemSelect) WHERE x.id = ?", arguments: [id.databaseValue])
                .map { try AssetTransferListItem(row: $0) }
        }
    }

    // MARK: Supporto

    /// Le colonne di un asset della join `alias`, con il prefisso `prefix`, per `Asset(row:prefix:)`.
    static func assetColumns(_ alias: String, prefix: String) -> String {
        [
            "id", "account_id", "name", "symbol", "kind", "currency", "current_price", "current_price_date",
            "is_archived", "sort_order", "created_at", "updated_at",
        ]
        .map { "\(alias).\($0) AS \(prefix)\($0)" }
        .joined(separator: ", ")
    }

    /// Colonne dell'asset con il prefisso `s_`, per `AssetTradeListItem(row:)`.
    static let tradeItemSelect = """
        SELECT t.*, \(assetColumns("s", prefix: "s_")), a.name AS account_name
        FROM asset_trade t
        JOIN asset s ON s.id = t.asset_id
        JOIN account a ON a.id = s.account_id
        """

    /// I due asset con i prefissi `fs_` e `ts_`, per `AssetTransferListItem(row:)`.
    static let transferItemSelect = """
        SELECT x.*, \(assetColumns("fs", prefix: "fs_")), \(assetColumns("ts", prefix: "ts_")),
               fa.name AS from_account_name, ta.name AS to_account_name
        FROM asset_transfer x
        JOIN asset fs ON fs.id = x.from_asset_id
        JOIN asset ts ON ts.id = x.to_asset_id
        JOIN account fa ON fa.id = fs.account_id
        JOIN account ta ON ta.id = ts.account_id
        """

    /// Asset con la posizione calcolata dai loro movimenti, nell'ordine dei conti e poi in quello scelto.
    static func fetchHoldings(
        where conditions: [String] = [],
        arguments: StatementArguments = StatementArguments(),
        in db: Database
    ) throws -> [AssetHolding] {
        var sql = "SELECT s.*, a.name AS account_name FROM asset s JOIN account a ON a.id = s.account_id"
        if !conditions.isEmpty {
            sql += " WHERE " + conditions.joined(separator: " AND ")
        }
        sql += " ORDER BY a.sort_order, a.created_at, s.sort_order, s.created_at"
        let rows = try Row.fetchAll(db, sql: sql, arguments: arguments)
        guard !rows.isEmpty else { return [] }

        // Tutti i movimenti di tutti gli asset: un trasferimento porta il costo da un asset all'altro.
        let portfolio = try AssetPortfolio(trades: try allTrades(in: db), transfers: try allTransfers(in: db))
        return try rows.map { row in
            let asset = try Asset(row: row)
            return AssetHolding(asset: asset, position: portfolio.position(of: asset.id), accountName: row["account_name"])
        }
    }

    /// Nuovo asset in coda a quelli del conto. Nella transazione di chi chiama.
    private static func insertAsset(
        name: String,
        symbol: String?,
        kind: AssetKind,
        currency: String,
        price: Int64?,
        priceDate: Day?,
        in account: AccountID,
        now: Date,
        db: Database
    ) throws -> Asset {
        let sortOrder = try Int.fetchOne(
            db,
            sql: "SELECT COALESCE(MAX(sort_order), -1) + 1 FROM asset WHERE account_id = ?",
            arguments: [account.databaseValue]
        ) ?? 0
        let asset = Asset(
            id: AssetID(), accountID: account, name: name, symbol: symbol, kind: kind, currency: currency,
            currentPrice: price, currentPriceDate: priceDate, isArchived: false, sortOrder: sortOrder,
            createdAt: now, updatedAt: now
        )
        let timestamp = Timestamp.string(now)
        try db.execute(
            sql: """
                INSERT INTO asset (id, account_id, name, symbol, kind, currency, current_price, current_price_date,
                                   sort_order, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                asset.id.databaseValue, account.databaseValue, name, symbol, kind.rawValue, currency,
                price, priceDate?.string, sortOrder, timestamp, timestamp,
            ]
        )
        return asset
    }

    private static func currency(of account: AccountID, in db: Database) throws -> String? {
        try String.fetchOne(db, sql: "SELECT currency FROM account WHERE id = ?", arguments: [account.databaseValue])
    }

    /// Tutti gli asset ripercorsi con `transfer` al posto della sua versione salvata, se c'è.
    private static func checkPortfolio(with transfer: AssetTransfer, in db: Database) throws {
        var transfers = try allTransfers(in: db).filter { $0.id != transfer.id }
        transfers.append(transfer)
        _ = try AssetPortfolio(trades: try allTrades(in: db), transfers: transfers)
    }

    /// Controlla e inserisce un movimento, poi aggiorna il prezzo attuale. Nella transazione di chi chiama.
    private static func insertTrade(_ draft: AssetTradeDraft, for asset: Asset, now: Date, in db: Database) throws -> AssetTrade {
        let trade = AssetTrade(
            id: AssetTradeID(),
            assetID: asset.id,
            kind: draft.kind,
            quantity: draft.quantity,
            amount: draft.amount,
            date: draft.date,
            note: draft.normalizedNote,
            createdAt: now,
            updatedAt: now
        )
        try check(trade, replacing: nil, asset: asset, in: db)
        let timestamp = Timestamp.string(now)
        try db.execute(
            sql: """
                INSERT INTO asset_trade (id, asset_id, kind, quantity, amount, date, note, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                trade.id.databaseValue, asset.id.databaseValue, trade.kind.rawValue, trade.quantity, trade.amount,
                trade.date.string, trade.note, timestamp, timestamp,
            ]
        )
        try updatePrice(of: asset, after: trade, timestamp: timestamp, in: db)
        return trade
    }

    /// Le regole che dipendono dai dati (§ 6.2), con `trade` al posto di `existing` se è una modifica:
    /// - su un asset archiviato non si compra e non si carica;
    /// - un acquisto non supera la liquidità del conto, senza contare il movimento che sostituisce;
    /// - ripercorrendo tutti i movimenti dell'asset, nessuna vendita supera la quantità posseduta.
    private static func check(_ trade: AssetTrade, replacing existing: AssetTrade?, asset: Asset, in db: Database) throws {
        if asset.isArchived, trade.kind != .sell, existing == nil {
            throw AssetTradeError.assetArchived
        }
        if trade.kind == .buy {
            guard let liquidity = try GRDBMovementRepository.liquidity(of: asset.accountID, in: db) else {
                throw RepositoryError.notFound
            }
            // In modifica, il movimento vecchio non c'è più: la sua variazione si annulla.
            let available = liquidity - (existing.map { $0.kind.liquidityChange(amount: $0.amount) } ?? 0)
            guard trade.amount <= available else {
                throw AssetTradeError.insufficientLiquidity(available: max(available, 0))
            }
        }
        var trades = try allTrades(in: db).filter { $0.id != trade.id }
        trades.append(trade)
        _ = try AssetPortfolio(trades: trades, transfers: try allTransfers(in: db))
    }

    /// Dopo un acquisto o una vendita il prezzo attuale diventa quello del movimento, se non è più vecchio
    /// dell'ultimo aggiornamento (§ 8.9): è il prezzo più fresco che l'app conosce.
    private static func updatePrice(of asset: Asset, after trade: AssetTrade, timestamp: String, in db: Database) throws {
        guard trade.kind != .opening else { return }
        if let date = asset.currentPriceDate, trade.date < date { return }
        try db.execute(
            sql: "UPDATE asset SET current_price = ?, current_price_date = ?, updated_at = ? WHERE id = ?",
            arguments: [
                TradeMath.unitPriceUnits(amount: trade.amount, quantity: trade.quantity), trade.date.string,
                timestamp, asset.id.databaseValue,
            ]
        )
    }

    static func fetchAsset(_ id: AssetID, in db: Database) throws -> Asset? {
        try Row.fetchOne(db, sql: "SELECT * FROM asset WHERE id = ?", arguments: [id.databaseValue])
            .map { try Asset(row: $0) }
    }

    private static func fetchTrade(_ id: AssetTradeID, in db: Database) throws -> AssetTrade? {
        try Row.fetchOne(db, sql: "SELECT * FROM asset_trade WHERE id = ?", arguments: [id.databaseValue])
            .map(AssetTrade.init(row:))
    }

    static func allTrades(in db: Database) throws -> [AssetTrade] {
        try Row.fetchAll(db, sql: "SELECT * FROM asset_trade").map(AssetTrade.init(row:))
    }

    static func allTransfers(in db: Database) throws -> [AssetTransfer] {
        try Row.fetchAll(db, sql: "SELECT * FROM asset_transfer").map(AssetTransfer.init(row:))
    }

    private static func fetchTransfer(_ id: AssetTransferID, in db: Database) throws -> AssetTransfer? {
        try Row.fetchOne(db, sql: "SELECT * FROM asset_transfer WHERE id = ?", arguments: [id.databaseValue])
            .map(AssetTransfer.init(row:))
    }
}
