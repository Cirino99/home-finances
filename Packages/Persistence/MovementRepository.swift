import Core
import Foundation
import GRDB

/// Letture che uniscono operazioni e trasferimenti (§ 6.3): elenco dei movimenti e saldi dei conti.
struct GRDBMovementRepository: MovementRepository {
    let database: AppDatabase

    func observeMovements(_ query: MovementQuery) -> AsyncThrowingStream<[MovementListItem], any Error> {
        database.observe { db in
            try Self.fetchMovements(query, in: db)
        }
    }

    func observeDayTotals(_ query: MovementQuery) -> AsyncThrowingStream<[Day: Int64], any Error> {
        database.observe { db in
            try Self.fetchDayTotals(query, in: db)
        }
    }

    func observeMovementMonths() -> AsyncThrowingStream<[YearMonth], any Error> {
        database.observe { db in
            let sql = """
                SELECT DISTINCT substr(date, 1, 7) AS month FROM (
                    SELECT date FROM operation
                    UNION ALL SELECT date FROM transfer
                    UNION ALL SELECT date FROM asset_trade WHERE kind IN ('buy', 'sell')
                    UNION ALL SELECT date FROM asset_transfer)
                ORDER BY month DESC
                """
            return try String.fetchAll(db, sql: sql).map { text in
                guard let month = YearMonth(string: text) else { throw PersistenceError.corruptedValue(column: "date") }
                return month
            }
        }
    }

    /// Liquidità, valore degli asset e patrimonio (§ 6.4), per tutti i conti.
    func observeBalances() -> AsyncThrowingStream<[AccountBalance], any Error> {
        database.observe { db in
            try Self.fetchBalances(in: db)
        }
    }

    func observeBalanceHistory(account: AccountID?) -> AsyncThrowingStream<BalanceHistory?, any Error> {
        database.observe { db in
            let id = account?.databaseValue
            let initialSQL = id == nil
                ? "SELECT COALESCE(SUM(initial_balance), 0) FROM account"
                : "SELECT initial_balance FROM account WHERE id = ?"
            guard let initial = try Int64.fetchOne(db, sql: initialSQL, arguments: id.map { StatementArguments([$0]) } ?? StatementArguments()) else {
                return nil
            }
            // Un movimento per riga con il suo effetto sulla liquidità, poi la somma progressiva nell'ordine degli
            // elenchi: data, creazione, id (M5). Per tutti i conti i trasferimenti tra conti si annullano e restano fuori.
            let accountFilter = id == nil ? "1" : "account_id = :id"
            let transfers = id == nil ? "" : """
                UNION ALL
                SELECT 'transfer', id, date, created_at, -amount FROM transfer WHERE from_account_id = :id
                UNION ALL
                SELECT 'transfer', id, date, created_at, amount FROM transfer WHERE to_account_id = :id
                """
            let sql = """
                WITH flow(type, id, date, created_at, delta) AS (
                    SELECT 'operation', id, date, created_at, CASE kind WHEN 'income' THEN amount ELSE -amount END
                    FROM operation WHERE \(accountFilter)
                    \(transfers)
                    UNION ALL
                    SELECT 'trade', t.id, t.date, t.created_at, CASE t.kind WHEN 'sell' THEN t.amount ELSE -t.amount END
                    FROM asset_trade t JOIN asset s ON s.id = t.asset_id
                    WHERE \(id == nil ? "1" : "s.account_id = :id") AND t.kind IN ('buy', 'sell')
                )
                SELECT type, id, date,
                       SUM(delta) OVER (ORDER BY date, created_at, id ROWS UNBOUNDED PRECEDING) AS total
                FROM flow
                ORDER BY date, created_at, id
                """
            let arguments = id.map { StatementArguments(["id": $0]) } ?? StatementArguments()
            let steps = try Row.fetchAll(db, sql: sql, arguments: arguments).map { row -> BalanceStep in
                let type: String = row["type"]
                let movement: MovementID = switch type {
                case "operation": .operation(try row.entityID("id"))
                case "transfer": .transfer(try row.entityID("id"))
                default: .assetTrade(try row.entityID("id"))
                }
                let dateText: String = row["date"]
                guard let date = Day(string: dateText) else { throw PersistenceError.corruptedValue(column: "date") }
                let total: Int64 = row["total"]
                return BalanceStep(movement: movement, date: date, balance: initial + total)
            }
            return BalanceHistory(initialBalance: initial, steps: steps, assets: try Self.assetValuation(account: id, in: db))
        }
    }

    /// Gli asset del conto, o di tutti, con tutti i movimenti di asset e i prezzi dei loro strumenti (C2).
    private static func assetValuation(account id: String?, in db: Database) throws -> AssetValuation {
        let filter = id == nil ? "" : "WHERE account_id = ?"
        var assets: [AssetID: InstrumentID] = [:]
        let arguments = id.map { StatementArguments([$0]) } ?? StatementArguments()
        for row in try Row.fetchAll(db, sql: "SELECT id, instrument_id FROM asset \(filter)", arguments: arguments) {
            assets[try row.entityID("id")] = try row.entityID("instrument_id")
        }
        guard !assets.isEmpty else { return .empty }
        let trades = try Row.fetchAll(db, sql: "SELECT * FROM asset_trade").map(AssetTrade.init(row:))
        let transfers = try Row.fetchAll(db, sql: "SELECT * FROM asset_transfer").map(AssetTransfer.init(row:))
        let instruments = Set(assets.values)
        let prices = try Row.fetchAll(db, sql: "SELECT * FROM instrument_price ORDER BY date")
            .map(InstrumentPrice.init(row:))
            .filter { instruments.contains($0.instrumentID) }
        return AssetValuation(
            trades: trades,
            transfers: transfers,
            assets: assets,
            prices: Dictionary(grouping: prices, by: \.instrumentID)
        )
    }

    func observeFirstMovementDay() -> AsyncThrowingStream<Day?, any Error> {
        database.observe { db in
            let sql = """
                SELECT MIN(first) FROM (
                    SELECT MIN(date) AS first FROM operation
                    UNION ALL SELECT MIN(date) FROM transfer
                    UNION ALL SELECT MIN(date) FROM asset_trade
                    UNION ALL SELECT MIN(date) FROM asset_transfer)
                """
            guard let text = try String.fetchOne(db, sql: sql) else { return nil }
            guard let day = Day(string: text) else { throw PersistenceError.corruptedValue(column: "date") }
            return day
        }
    }

    /// Colonne di `AccountBalance(row:)`: saldo iniziale + entrate − uscite + trasferimenti ricevuti − inviati
    /// − acquisti + vendite. I carichi di asset già posseduti non contano.
    private static let balanceSelect = """
        SELECT a.*,
            COALESCE((SELECT SUM(amount) FROM operation WHERE account_id = a.id AND kind = 'income'), 0) AS income,
            COALESCE((SELECT SUM(amount) FROM operation WHERE account_id = a.id AND kind = 'expense'), 0) AS expense,
            COALESCE((SELECT SUM(amount) FROM transfer WHERE to_account_id = a.id), 0) AS received,
            COALESCE((SELECT SUM(amount) FROM transfer WHERE from_account_id = a.id), 0) AS sent,
            COALESCE((SELECT SUM(t.amount) FROM asset_trade t JOIN asset s ON s.id = t.asset_id
                      WHERE s.account_id = a.id AND t.kind = 'buy'), 0) AS bought,
            COALESCE((SELECT SUM(t.amount) FROM asset_trade t JOIN asset s ON s.id = t.asset_id
                      WHERE s.account_id = a.id AND t.kind = 'sell'), 0) AS sold
        FROM account a
        """

    static func fetchBalances(in db: Database) throws -> [AccountBalance] {
        // Il valore degli asset richiede il costo medio: si calcola qui, non in SQL.
        let holdings = Dictionary(grouping: try GRDBAssetRepository.fetchHoldings(in: db), by: \.asset.accountID)
        return try Row.fetchAll(db, sql: "\(balanceSelect) ORDER BY a.sort_order, a.created_at").map { row in
            let accountID: AccountID = try row.entityID("id")
            let open = holdings[accountID, default: []].filter(\.position.isOpen)
            return try AccountBalance(
                row: row,
                assetsValue: open.reduce(0) { $0 + $1.value },
                openAssetCount: open.count
            )
        }
    }

    /// Liquidità attuale di un conto, per il controllo degli acquisti. `nil` se il conto non esiste.
    static func liquidity(of account: AccountID, in db: Database) throws -> Int64? {
        try Row.fetchOne(db, sql: "\(balanceSelect) WHERE a.id = ?", arguments: [account.databaseValue])
            .map { try AccountBalance(row: $0).balance }
    }

    // MARK: Elenco

    /// Stesse colonne, con gli stessi nomi, in tutte le parti della `UNION ALL`.
    /// `movement_type` dice quale forma leggere (`MovementListItem(row:)`).
    private static let operationSelect = """
        SELECT 'operation' AS movement_type,
               o.id AS id, o.kind AS kind, o.amount AS amount, o.currency AS currency, o.date AS date,
               o.account_id AS account_id, o.category_id AS category_id,
               NULL AS from_account_id, NULL AS to_account_id,
               o.note AS note, o.created_at AS created_at, o.updated_at AS updated_at,
               c.id AS c_id, c.name AS c_name, c.kind AS c_kind, c.symbol AS c_symbol, c.color AS c_color,
               c.is_archived AS c_is_archived, c.sort_order AS c_sort_order,
               c.created_at AS c_created_at, c.updated_at AS c_updated_at,
               a.name AS account_name, NULL AS from_account_name, NULL AS to_account_name,
               NULL AS asset_id, NULL AS quantity,
               \(GRDBAssetRepository.nullAssetColumns(prefix: "s_")),
               NULL AS from_asset_id, NULL AS to_asset_id,
               \(GRDBAssetRepository.nullAssetColumns(prefix: "ts_"))
        FROM operation o
        JOIN category c ON c.id = o.category_id
        JOIN account a ON a.id = o.account_id
        """

    private static let transferSelect = """
        SELECT 'transfer' AS movement_type,
               t.id AS id, NULL AS kind, t.amount AS amount, t.currency AS currency, t.date AS date,
               NULL AS account_id, NULL AS category_id,
               t.from_account_id AS from_account_id, t.to_account_id AS to_account_id,
               t.note AS note, t.created_at AS created_at, t.updated_at AS updated_at,
               NULL AS c_id, NULL AS c_name, NULL AS c_kind, NULL AS c_symbol, NULL AS c_color,
               NULL AS c_is_archived, NULL AS c_sort_order,
               NULL AS c_created_at, NULL AS c_updated_at,
               NULL AS account_name, fa.name AS from_account_name, ta.name AS to_account_name,
               NULL AS asset_id, NULL AS quantity,
               \(GRDBAssetRepository.nullAssetColumns(prefix: "s_")),
               NULL AS from_asset_id, NULL AS to_asset_id,
               \(GRDBAssetRepository.nullAssetColumns(prefix: "ts_"))
        FROM transfer t
        JOIN account fa ON fa.id = t.from_account_id
        JOIN account ta ON ta.id = t.to_account_id
        """

    /// Acquisti e vendite di asset (§ 8.9), con l'asset nelle colonne `s_` come `AssetTradeListItem(row:)`.
    /// Gli asset già posseduti non sono movimenti di liquidità e restano fuori.
    private static let assetTradeSelect = """
        SELECT 'asset_trade' AS movement_type,
               t.id AS id, t.kind AS kind, t.amount AS amount, s.currency AS currency, t.date AS date,
               s.account_id AS account_id, NULL AS category_id,
               NULL AS from_account_id, NULL AS to_account_id,
               t.note AS note, t.created_at AS created_at, t.updated_at AS updated_at,
               NULL AS c_id, NULL AS c_name, NULL AS c_kind, NULL AS c_symbol, NULL AS c_color,
               NULL AS c_is_archived, NULL AS c_sort_order,
               NULL AS c_created_at, NULL AS c_updated_at,
               a.name AS account_name, NULL AS from_account_name, NULL AS to_account_name,
               t.asset_id AS asset_id, t.quantity AS quantity,
               \(GRDBAssetRepository.assetColumns("s", prefix: "s_")),
               NULL AS from_asset_id, NULL AS to_asset_id,
               \(GRDBAssetRepository.nullAssetColumns(prefix: "ts_"))
        FROM asset_trade t
        JOIN \(GRDBAssetRepository.assetRelation) s ON s.id = t.asset_id
        JOIN account a ON a.id = s.account_id
        """

    /// Trasferimenti di asset tra conti (PIANO-ASSET § 5.3): senza importo, con l'asset di origine nelle
    /// colonne `s_` e quello di destinazione nelle `ts_`.
    private static let assetTransferSelect = """
        SELECT 'asset_transfer' AS movement_type,
               x.id AS id, NULL AS kind, NULL AS amount, fs.currency AS currency, x.date AS date,
               NULL AS account_id, NULL AS category_id,
               fs.account_id AS from_account_id, ts.account_id AS to_account_id,
               x.note AS note, x.created_at AS created_at, x.updated_at AS updated_at,
               NULL AS c_id, NULL AS c_name, NULL AS c_kind, NULL AS c_symbol, NULL AS c_color,
               NULL AS c_is_archived, NULL AS c_sort_order,
               NULL AS c_created_at, NULL AS c_updated_at,
               NULL AS account_name, fa.name AS from_account_name, ta.name AS to_account_name,
               NULL AS asset_id, x.quantity AS quantity,
               \(GRDBAssetRepository.assetColumns("fs", prefix: "s_")),
               x.from_asset_id AS from_asset_id, x.to_asset_id AS to_asset_id,
               \(GRDBAssetRepository.assetColumns("ts", prefix: "ts_"))
        FROM asset_transfer x
        JOIN \(GRDBAssetRepository.assetRelation) fs ON fs.id = x.from_asset_id
        JOIN \(GRDBAssetRepository.assetRelation) ts ON ts.id = x.to_asset_id
        JOIN account fa ON fa.id = fs.account_id
        JOIN account ta ON ta.id = ts.account_id
        """

    static func fetchMovements(_ query: MovementQuery, in db: Database) throws -> [MovementListItem] {
        // Una parte non può contribuire alla pagina con più righe di quelle che la pagina contiene.
        guard case let (parts, partArguments)? = union(query, partLimit: query.limit + query.offset) else { return [] }
        var arguments = partArguments
        // L'id rende stabile la paginazione tra righe con la stessa data e lo stesso istante di creazione.
        let sql = """
            SELECT * FROM (\(parts))
            ORDER BY date DESC, created_at DESC, id DESC
            LIMIT ? OFFSET ?
            """
        arguments += [query.limit, query.offset]
        return try Row.fetchAll(db, sql: sql, arguments: arguments).map(MovementListItem.init(row:))
    }

    /// Entrate − uscite per giorno dei movimenti di `query`, tutte le pagine (MIGLIORIE-GRAFICHE G4): operazioni,
    /// acquisti (−) e vendite (+); i trasferimenti solo con il filtro per conto, con il segno visto dal conto.
    static func fetchDayTotals(_ query: MovementQuery, in db: Database) throws -> [Day: Int64] {
        guard case let (parts, partArguments)? = union(query, partLimit: nil) else { return [:] }
        var arguments = partArguments
        let transferSign: String
        if let accountID = query.accountID {
            transferSign = "CASE WHEN to_account_id = ? THEN amount WHEN from_account_id = ? THEN -amount ELSE 0 END"
            arguments = StatementArguments([accountID.databaseValue, accountID.databaseValue]) + arguments
        } else {
            transferSign = "0"
        }
        let sql = """
            SELECT date, SUM(CASE movement_type
                WHEN 'operation' THEN CASE kind WHEN 'income' THEN amount ELSE -amount END
                WHEN 'asset_trade' THEN CASE kind WHEN 'sell' THEN amount ELSE -amount END
                WHEN 'transfer' THEN \(transferSign)
                ELSE 0 END) AS total
            FROM (\(parts))
            GROUP BY date
            """
        var totals: [Day: Int64] = [:]
        for row in try Row.fetchAll(db, sql: sql, arguments: arguments) {
            let text: String = row["date"]
            guard let day = Day(string: text) else { throw PersistenceError.corruptedValue(column: "date") }
            totals[day] = row["total"]
        }
        return totals
    }

    /// L'unione delle parti che `query` chiede, con i suoi argomenti; `nil` se non ne chiede nessuna. Con
    /// `partLimit` ogni parte prende solo le righe che possono finire nella pagina; senza, tutte.
    private static func union(_ query: MovementQuery, partLimit: Int?) -> (String, StatementArguments)? {
        var parts: [String] = []
        var arguments = StatementArguments()
        func append(_ base: String, _ conditions: [String]) {
            if let partLimit {
                parts.append(limited(select(base, where: conditions)))
                arguments += [partLimit]
            } else {
                parts.append(select(base, where: conditions))
            }
        }
        let searchPattern = query.searchText
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : "%\(GRDBOperationRepository.escapingLikeWildcards($0))%" }

        if query.includesOperations {
            var conditions: [String] = []
            if let period = query.period {
                conditions.append("o.date BETWEEN ? AND ?")
                arguments += [period.firstDay.string, period.lastDay.string]
            }
            if let kind = query.kind?.operationKind {
                conditions.append("o.kind = ?")
                arguments += [kind.rawValue]
            }
            if let categoryID = query.categoryID {
                conditions.append("o.category_id = ?")
                arguments += [categoryID.databaseValue]
            }
            if let accountID = query.accountID {
                conditions.append("o.account_id = ?")
                arguments += [accountID.databaseValue]
            }
            if let searchPattern {
                // Anche il nome del conto, come per i trasferimenti: il campo invita a cercare per conto.
                conditions.append(#"(o.note LIKE ? ESCAPE '\' OR c.name LIKE ? ESCAPE '\' OR a.name LIKE ? ESCAPE '\')"#)
                arguments += [searchPattern, searchPattern, searchPattern]
            }
            append(operationSelect, conditions)
        }

        if query.includesTransfers {
            var conditions: [String] = []
            if let period = query.period {
                conditions.append("t.date BETWEEN ? AND ?")
                arguments += [period.firstDay.string, period.lastDay.string]
            }
            if let accountID = query.accountID {
                conditions.append("(t.from_account_id = ? OR t.to_account_id = ?)")
                arguments += [accountID.databaseValue, accountID.databaseValue]
            }
            if let searchPattern {
                conditions.append(#"(t.note LIKE ? ESCAPE '\' OR fa.name LIKE ? ESCAPE '\' OR ta.name LIKE ? ESCAPE '\')"#)
                arguments += [searchPattern, searchPattern, searchPattern]
            }
            append(transferSelect, conditions)
        }

        if query.includesAssetTrades {
            var conditions = ["t.kind IN ('buy', 'sell')"]
            if let tradeKind = query.assetTradeKind {
                conditions = ["t.kind = ?"]
                arguments += [tradeKind.rawValue]
            }
            if let period = query.period {
                conditions.append("t.date BETWEEN ? AND ?")
                arguments += [period.firstDay.string, period.lastDay.string]
            }
            if let accountID = query.accountID {
                conditions.append("s.account_id = ?")
                arguments += [accountID.databaseValue]
            }
            if let searchPattern {
                conditions.append(#"(t.note LIKE ? ESCAPE '\' OR s.name LIKE ? ESCAPE '\' OR s.symbol LIKE ? ESCAPE '\' OR a.name LIKE ? ESCAPE '\')"#)
                arguments += [searchPattern, searchPattern, searchPattern, searchPattern]
            }
            append(assetTradeSelect, conditions)
        }

        if query.includesAssetTransfers {
            var conditions: [String] = []
            if let period = query.period {
                conditions.append("x.date BETWEEN ? AND ?")
                arguments += [period.firstDay.string, period.lastDay.string]
            }
            if let accountID = query.accountID {
                // Per entrambi i conti, come i trasferimenti di liquidità.
                conditions.append("(fs.account_id = ? OR ts.account_id = ?)")
                arguments += [accountID.databaseValue, accountID.databaseValue]
            }
            if let searchPattern {
                conditions.append(#"(x.note LIKE ? ESCAPE '\' OR fs.name LIKE ? ESCAPE '\' OR fs.symbol LIKE ? ESCAPE '\' OR fa.name LIKE ? ESCAPE '\' OR ta.name LIKE ? ESCAPE '\')"#)
                arguments += [searchPattern, searchPattern, searchPattern, searchPattern, searchPattern]
            }
            append(assetTransferSelect, conditions)
        }

        guard !parts.isEmpty else { return nil }
        return (parts.joined(separator: " UNION ALL "), arguments)
    }

    /// Ogni parte prende solo le righe che possono finire nella pagina, con il suo indice sulla data:
    /// l'unione da ordinare resta piccola anche con anni di movimenti (ANALISI-DB P1).
    private static func limited(_ part: String) -> String {
        "SELECT * FROM (\(part) ORDER BY date DESC, created_at DESC, id DESC LIMIT ?)"
    }

    private static func select(_ base: String, where conditions: [String]) -> String {
        conditions.isEmpty ? base : base + " WHERE " + conditions.joined(separator: " AND ")
    }
}
