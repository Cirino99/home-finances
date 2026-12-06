import Core
import Foundation
import GRDB

/// Migrazione `v5` (PIANO-ANAGRAFICA-ASSET § 2.2 e § 2.3): l'anagrafica degli strumenti e lo storico dei prezzi.
/// La tabella `asset` diventa la posizione di uno strumento in un conto.
///
/// GRDB esegue la migrazione in una transazione, con le chiavi esterne controllate alla fine: se la verifica
/// finale non torna, nulla cambia e il database resta alla `v4`.
enum InstrumentMigration {
    enum Failure: Error, Equatable {
        /// Liquidità o quote dei conti diverse da prima: non dovrebbe mai succedere.
        case verificationFailed
    }

    static func migrate(_ db: Database) throws {
        let before = try Snapshot(db)
        let oldAssets = try Row.fetchAll(db, sql: "SELECT * FROM asset ORDER BY created_at, id").map(OldAsset.init(row:))

        try db.execute(sql: """
            CREATE TABLE instrument (
                id           TEXT PRIMARY KEY NOT NULL,
                name         TEXT NOT NULL,
                symbol       TEXT,
                kind         TEXT NOT NULL CHECK (kind IN ('stock','etf','bond','crypto','commodity','other')),
                currency     TEXT NOT NULL,
                is_archived  INTEGER NOT NULL DEFAULT 0,
                created_at   TEXT NOT NULL,
                updated_at   TEXT NOT NULL
            );
            CREATE UNIQUE INDEX idx_instrument_symbol ON instrument(symbol COLLATE NOCASE) WHERE symbol IS NOT NULL;

            CREATE TABLE instrument_price (
                instrument_id  TEXT NOT NULL REFERENCES instrument(id) ON DELETE CASCADE,
                date           TEXT NOT NULL,
                price          INTEGER NOT NULL CHECK (price >= 0),
                source         TEXT NOT NULL CHECK (source IN ('manual','trade')),
                updated_at     TEXT NOT NULL,
                PRIMARY KEY (instrument_id, date)
            );
            """)

        // 1. Uno strumento per gruppo: stesso simbolo, oppure, senza simbolo, stesso nome.
        var instrumentOfKey: [String: String] = [:]
        var groups: [String: [OldAsset]] = [:]
        var keys: [String] = []
        for asset in oldAssets {
            if groups[asset.groupKey] == nil {
                keys.append(asset.groupKey)
            }
            groups[asset.groupKey, default: []].append(asset)
        }
        for key in keys {
            let members = groups[key] ?? []
            // Nome, simbolo e tipo dall'asset modificato per ultimo.
            guard let latest = members.max(by: { $0.updatedAt < $1.updatedAt }),
                  let first = members.min(by: { $0.createdAt < $1.createdAt })
            else { continue }
            let id = UUID().uuidString
            instrumentOfKey[key] = id
            try db.execute(
                sql: """
                    INSERT INTO instrument (id, name, symbol, kind, currency, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [id, latest.name, latest.symbol?.uppercased(), latest.kind, latest.currency, first.createdAt, latest.updatedAt]
            )
        }

        // 2. Una posizione per strumento e conto: le altre confluiscono nella prima, con i loro movimenti.
        var positionOf: [String: String] = [:]
        var positions: [(asset: OldAsset, instrument: String)] = []
        var positionByPair: [String: String] = [:]
        for asset in oldAssets.sorted(by: { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }) {
            guard let instrument = instrumentOfKey[asset.groupKey] else { continue }
            let pair = "\(asset.accountID)|\(instrument)"
            if let primary = positionByPair[pair] {
                positionOf[asset.id] = primary
            } else {
                positionByPair[pair] = asset.id
                positionOf[asset.id] = asset.id
                positions.append((asset, instrument))
            }
        }
        for (old, primary) in positionOf where old != primary {
            try db.execute(sql: "UPDATE asset_trade SET asset_id = ? WHERE asset_id = ?", arguments: [primary, old])
            try db.execute(sql: "UPDATE asset_transfer SET from_asset_id = ? WHERE from_asset_id = ?", arguments: [primary, old])
            try db.execute(sql: "UPDATE asset_transfer SET to_asset_id = ? WHERE to_asset_id = ?", arguments: [primary, old])
        }

        // 3. La tabella `asset` ricreata come posizione, nel modo che SQLite raccomanda: nuova tabella, copia,
        //    eliminazione della vecchia e cambio di nome.
        try db.execute(sql: """
            CREATE TABLE asset_new (
                id             TEXT PRIMARY KEY NOT NULL,
                account_id     TEXT NOT NULL REFERENCES account(id) ON DELETE RESTRICT,
                instrument_id  TEXT NOT NULL REFERENCES instrument(id) ON DELETE RESTRICT,
                is_archived    INTEGER NOT NULL DEFAULT 0,
                sort_order     INTEGER NOT NULL DEFAULT 0,
                created_at     TEXT NOT NULL,
                updated_at     TEXT NOT NULL,
                UNIQUE (account_id, instrument_id)
            );
            """)
        for (asset, instrument) in positions {
            try db.execute(
                sql: """
                    INSERT INTO asset_new (id, account_id, instrument_id, is_archived, sort_order, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [asset.id, asset.accountID, instrument, asset.isArchived, asset.sortOrder, asset.createdAt, asset.updatedAt]
            )
        }
        try db.execute(sql: """
            DROP TABLE asset;
            ALTER TABLE asset_new RENAME TO asset;
            CREATE INDEX idx_asset_account    ON asset(account_id);
            CREATE INDEX idx_asset_instrument ON asset(instrument_id);
            """)

        // 4. Lo storico dei prezzi: i prezzi dei movimenti di ogni giorno, e i prezzi attuali di prima.
        try insertPrices(oldAssets: oldAssets, instrumentOfKey: instrumentOfKey, in: db)

        // 5. Verifica: stessa liquidità per conto e stesse quote per strumento e conto.
        let after = try Snapshot(db)
        guard after.liquidityByAccount == before.liquidityByAccount else { throw Failure.verificationFailed }
        if let quantitiesBefore = before.quantityByAsset, let quantitiesAfter = after.quantityByAsset {
            var expected: [String: Int64] = [:]
            for (old, quantity) in quantitiesBefore {
                guard let position = positionOf[old] else { throw Failure.verificationFailed }
                expected[position, default: 0] += quantity
            }
            guard expected.filter({ $0.value != 0 }) == quantitiesAfter.filter({ $0.value != 0 }) else {
                throw Failure.verificationFailed
            }
        }
    }

    /// Per ogni strumento: un prezzo `trade` per ogni giorno con acquisti o vendite, e il prezzo attuale di ogni
    /// asset di prima. Questo è `manual`, a meno che non coincida con quello dei movimenti del suo giorno: allora
    /// veniva da lì. Nello stesso giorno, tra due prezzi attuali vale quello dell'asset modificato per ultimo.
    private static func insertPrices(oldAssets: [OldAsset], instrumentOfKey: [String: String], in db: Database) throws {
        let trades = try Row.fetchAll(
            db,
            sql: "SELECT t.*, p.instrument_id AS instrument_id FROM asset_trade t JOIN asset p ON p.id = t.asset_id"
        )
        var tradesByInstrument: [String: [AssetTrade]] = [:]
        for row in trades {
            tradesByInstrument[row["instrument_id"] as String, default: []].append(try AssetTrade(row: row))
        }

        struct Price {
            let price: Int64
            let source: InstrumentPriceSource
            let updatedAt: String
        }
        var prices: [String: [Day: Price]] = [:]

        for (instrument, trades) in tradesByInstrument {
            for day in Set(trades.map(\.date)) {
                guard let result = InstrumentPricing.price(on: day, manual: nil, trades: trades) else { continue }
                let updatedAt = trades.filter { $0.date == day }.map(\.updatedAt).max() ?? Date()
                prices[instrument, default: [:]][day] = Price(
                    price: result.price, source: result.source, updatedAt: Timestamp.string(updatedAt)
                )
            }
        }
        for asset in oldAssets.sorted(by: { $0.updatedAt < $1.updatedAt }) {
            guard let instrument = instrumentOfKey[asset.groupKey],
                  let price = asset.currentPrice, let date = asset.currentPriceDate
            else { continue }
            if let existing = prices[instrument]?[date], existing.source == .trade, existing.price == price {
                continue
            }
            prices[instrument, default: [:]][date] = Price(price: price, source: .manual, updatedAt: asset.updatedAt)
        }

        for (instrument, days) in prices {
            for (day, price) in days {
                try db.execute(
                    sql: """
                        INSERT INTO instrument_price (instrument_id, date, price, source, updated_at)
                        VALUES (?, ?, ?, ?, ?)
                        """,
                    arguments: [instrument, day.string, price.price, price.source.rawValue, price.updatedAt]
                )
            }
        }
    }

    /// Un asset della `v4`, letto prima della migrazione.
    private struct OldAsset {
        let id: String
        let accountID: String
        let name: String
        let symbol: String?
        let kind: String
        let currency: String
        let currentPrice: Int64?
        let currentPriceDate: Day?
        let isArchived: Bool
        let sortOrder: Int
        let createdAt: String
        let updatedAt: String

        init(row: Row) {
            id = row["id"]
            accountID = row["account_id"]
            name = row["name"]
            symbol = row["symbol"]
            kind = row["kind"]
            currency = row["currency"]
            currentPrice = row["current_price"]
            currentPriceDate = (row["current_price_date"] as String?).flatMap(Day.init(string:))
            isArchived = row["is_archived"]
            sortOrder = row["sort_order"]
            createdAt = row["created_at"]
            updatedAt = row["updated_at"]
        }

        /// Stesso simbolo, senza distinguere maiuscole e minuscole; senza simbolo, stesso nome.
        var groupKey: String {
            if let symbol, !symbol.isEmpty {
                return "symbol:" + symbol.uppercased()
            }
            return "name:" + name.lowercased()
        }
    }

    /// Ciò che la migrazione non deve cambiare.
    private struct Snapshot {
        let liquidityByAccount: [String: Int64]
        /// Quote di ogni asset. `nil` se i movimenti salvati non si ripercorrono: allora non si confronta.
        let quantityByAsset: [String: Int64]?

        init(_ db: Database) throws {
            var liquidity: [String: Int64] = [:]
            let rows = try Row.fetchAll(db, sql: """
                SELECT s.account_id AS account_id,
                       SUM(CASE t.kind WHEN 'buy' THEN -t.amount WHEN 'sell' THEN t.amount ELSE 0 END) AS change
                FROM asset_trade t JOIN asset s ON s.id = t.asset_id
                GROUP BY s.account_id
                """)
            for row in rows {
                liquidity[row["account_id"]] = row["change"]
            }
            liquidityByAccount = liquidity

            let trades = try Row.fetchAll(db, sql: "SELECT * FROM asset_trade").map(AssetTrade.init(row:))
            let transfers = try Row.fetchAll(db, sql: "SELECT * FROM asset_transfer").map(AssetTransfer.init(row:))
            if let portfolio = try? AssetPortfolio(trades: trades, transfers: transfers) {
                let ids = Set(trades.map(\.assetID) + transfers.flatMap { [$0.fromAssetID, $0.toAssetID] })
                var quantities: [String: Int64] = [:]
                for id in ids {
                    quantities[id.rawValue.uuidString] = portfolio.position(of: id).quantity
                }
                quantityByAsset = quantities
            } else {
                quantityByAsset = nil
            }
        }
    }
}
