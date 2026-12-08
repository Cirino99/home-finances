import Core
import Foundation
import GRDB

/// Conversione tra righe SQL e modelli di dominio: `Core` non conosce GRDB.
extension Row {
    func entityID<Entity>(_ column: String) throws -> EntityID<Entity> {
        let string: String = self[column]
        guard let uuid = UUID(uuidString: string) else {
            throw PersistenceError.corruptedValue(column: column)
        }
        return EntityID(rawValue: uuid)
    }

    func timestamp(_ column: String) throws -> Date {
        let string: String = self[column]
        return try Timestamp.date(string)
    }

    func kind(_ column: String) throws -> OperationKind {
        let string: String = self[column]
        guard let kind = OperationKind(rawValue: string) else {
            throw PersistenceError.corruptedValue(column: column)
        }
        return kind
    }

    func day(_ column: String) throws -> Day {
        let string: String = self[column]
        guard let day = Day(string: string) else {
            throw PersistenceError.corruptedValue(column: column)
        }
        return day
    }

    func periodTotals() -> PeriodTotals {
        PeriodTotals(income: self["income"], expense: self["expense"])
    }
}

extension Account {
    /// Un file da importare con il solo schema v1 non ha tipo né colore: il conto è corrente, e il migratore lo
    /// sistema dopo l'import. Un tipo sconosciuto invece è un file manomesso, e si rifiuta (§ 10.4).
    init(row: Row) throws {
        let kind: AccountKind
        if let rawKind: String = row["kind"] {
            guard let value = AccountKind(rawValue: rawKind) else { throw PersistenceError.corruptedValue(column: "kind") }
            kind = value
        } else {
            kind = .checking
        }
        let colorName: String? = row["color"]
        self.init(
            id: try row.entityID("id"),
            name: row["name"],
            currency: row["currency"],
            initialBalance: row["initial_balance"],
            isArchived: row["is_archived"],
            sortOrder: row["sort_order"],
            createdAt: try row.timestamp("created_at"),
            updatedAt: try row.timestamp("updated_at"),
            kind: kind,
            color: colorName.flatMap(CategoryColor.init(rawValue:))
        )
    }
}

extension OperationCategory {
    /// `prefix` per le righe di una join, dove le colonne della categoria hanno un alias.
    init(row: Row, prefix: String = "") throws {
        let colorName: String = row[prefix + "color"]
        self.init(
            id: try row.entityID(prefix + "id"),
            name: row[prefix + "name"],
            kind: try row.kind(prefix + "kind"),
            symbol: row[prefix + "symbol"],
            color: CategoryColor(rawValue: colorName) ?? .gray,
            isArchived: row[prefix + "is_archived"],
            sortOrder: row[prefix + "sort_order"],
            createdAt: try row.timestamp(prefix + "created_at"),
            updatedAt: try row.timestamp(prefix + "updated_at")
        )
    }
}

extension FinanceOperation {
    init(row: Row) throws {
        self.init(
            id: try row.entityID("id"),
            kind: try row.kind("kind"),
            amount: row["amount"],
            currency: row["currency"],
            date: try row.day("date"),
            accountID: try row.entityID("account_id"),
            categoryID: try row.entityID("category_id"),
            note: row["note"],
            createdAt: try row.timestamp("created_at"),
            updatedAt: try row.timestamp("updated_at")
        )
    }
}

extension OperationListItem {
    init(row: Row) throws {
        self.init(
            operation: try FinanceOperation(row: row),
            category: try OperationCategory(row: row, prefix: "c_"),
            accountName: row["account_name"]
        )
    }
}

extension AccountTransfer {
    init(row: Row) throws {
        self.init(
            id: try row.entityID("id"),
            amount: row["amount"],
            currency: row["currency"],
            date: try row.day("date"),
            fromAccountID: try row.entityID("from_account_id"),
            toAccountID: try row.entityID("to_account_id"),
            note: row["note"],
            createdAt: try row.timestamp("created_at"),
            updatedAt: try row.timestamp("updated_at")
        )
    }
}

extension TransferListItem {
    init(row: Row) throws {
        self.init(
            transfer: try AccountTransfer(row: row),
            fromAccountName: row["from_account_name"],
            toAccountName: row["to_account_name"]
        )
    }
}

extension MovementListItem {
    /// Righe dell'elenco dei movimenti: `movement_type` dice quale forma leggere.
    init(row: Row) throws {
        let type: String = row["movement_type"]
        switch type {
        case "operation": self = .operation(try OperationListItem(row: row))
        case "transfer": self = .transfer(try TransferListItem(row: row))
        case "asset_trade": self = .assetTrade(try AssetTradeListItem(row: row))
        case "asset_transfer": self = .assetTransfer(try AssetTransferListItem(row: row, fromPrefix: "s_"))
        default: throw PersistenceError.corruptedValue(column: "movement_type")
        }
    }
}

extension AccountBalance {
    /// Il valore degli asset non viene da SQL: serve il costo medio, calcolato in `AssetPosition`.
    init(row: Row, assetsValue: Int64 = 0, openAssetCount: Int = 0) throws {
        self.init(
            account: try Account(row: row),
            income: row["income"],
            expense: row["expense"],
            received: row["received"],
            sent: row["sent"],
            bought: row["bought"],
            sold: row["sold"],
            assetsValue: assetsValue,
            openAssetCount: openAssetCount
        )
    }
}

extension Asset {
    /// `prefix` per le righe di una join, dove le colonne dell'asset hanno un alias.
    init(row: Row, prefix: String = "") throws {
        let kindName: String = row[prefix + "kind"]
        guard let kind = AssetKind(rawValue: kindName) else {
            throw PersistenceError.corruptedValue(column: prefix + "kind")
        }
        let priceDate: String? = row[prefix + "current_price_date"]
        self.init(
            id: try row.entityID(prefix + "id"),
            accountID: try row.entityID(prefix + "account_id"),
            instrumentID: try row.entityID(prefix + "instrument_id"),
            name: row[prefix + "name"],
            symbol: row[prefix + "symbol"],
            kind: kind,
            currency: row[prefix + "currency"],
            currentPrice: row[prefix + "current_price"],
            currentPriceDate: try priceDate.map { string in
                guard let day = Day(string: string) else {
                    throw PersistenceError.corruptedValue(column: prefix + "current_price_date")
                }
                return day
            },
            isArchived: row[prefix + "is_archived"],
            sortOrder: row[prefix + "sort_order"],
            createdAt: try row.timestamp(prefix + "created_at"),
            updatedAt: try row.timestamp(prefix + "updated_at")
        )
    }
}

extension AssetTrade {
    init(row: Row) throws {
        let kindName: String = row["kind"]
        guard let kind = AssetTradeKind(rawValue: kindName) else {
            throw PersistenceError.corruptedValue(column: "kind")
        }
        self.init(
            id: try row.entityID("id"),
            assetID: try row.entityID("asset_id"),
            kind: kind,
            quantity: row["quantity"],
            amount: row["amount"],
            date: try row.day("date"),
            note: row["note"],
            createdAt: try row.timestamp("created_at"),
            updatedAt: try row.timestamp("updated_at")
        )
    }
}

extension AssetTransfer {
    init(row: Row) throws {
        self.init(
            id: try row.entityID("id"),
            fromAssetID: try row.entityID("from_asset_id"),
            toAssetID: try row.entityID("to_asset_id"),
            quantity: row["quantity"],
            date: try row.day("date"),
            note: row["note"],
            createdAt: try row.timestamp("created_at"),
            updatedAt: try row.timestamp("updated_at")
        )
    }
}

extension AssetTransferListItem {
    /// I due asset hanno le colonne con i prefissi `fs_` e `ts_` (`GRDBAssetRepository.transferItemSelect`);
    /// nell'elenco dei movimenti l'origine usa `s_`, le colonne degli asset già presenti.
    init(row: Row, fromPrefix: String = "fs_", toPrefix: String = "ts_") throws {
        self.init(
            transfer: try AssetTransfer(row: row),
            fromAsset: try Asset(row: row, prefix: fromPrefix),
            toAsset: try Asset(row: row, prefix: toPrefix),
            fromAccountName: row["from_account_name"],
            toAccountName: row["to_account_name"]
        )
    }
}

extension AssetTradeListItem {
    init(row: Row) throws {
        self.init(
            trade: try AssetTrade(row: row),
            asset: try Asset(row: row, prefix: "s_"),
            accountName: row["account_name"]
        )
    }
}

extension EntityID {
    /// Forma salvata nelle colonne `TEXT`.
    var databaseValue: String {
        rawValue.uuidString
    }
}

extension Instrument {
    init(row: Row) throws {
        let kindName: String = row["kind"]
        guard let kind = AssetKind(rawValue: kindName) else {
            throw PersistenceError.corruptedValue(column: "kind")
        }
        self.init(
            id: try row.entityID("id"),
            name: row["name"],
            symbol: row["symbol"],
            kind: kind,
            currency: row["currency"],
            isArchived: row["is_archived"],
            createdAt: try row.timestamp("created_at"),
            updatedAt: try row.timestamp("updated_at")
        )
    }
}

extension InstrumentPrice {
    init(row: Row) throws {
        let sourceName: String = row["source"]
        guard let source = InstrumentPriceSource(rawValue: sourceName) else {
            throw PersistenceError.corruptedValue(column: "source")
        }
        self.init(
            instrumentID: try row.entityID("instrument_id"),
            date: try row.day("date"),
            price: row["price"],
            source: source,
            updatedAt: try row.timestamp("updated_at")
        )
    }
}
