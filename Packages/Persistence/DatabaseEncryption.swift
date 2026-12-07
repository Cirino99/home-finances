import Foundation
import GRDB

public enum DatabaseEncryptionError: Error, Equatable {
    /// Il file cifrato non è identico all'originale: niente sostituzione.
    case verificationFailed
}

/// Copie da file in chiaro a file cifrati con SQLCipher (§ 5.7), per l'import: i file esportati sono in chiaro.
/// La copia in chiaro per l'export è `AppDatabase.exportCopy(to:encryptionKey:)`.
enum DatabaseEncryption {
    /// Scrive in `destination` una copia cifrata con `key` del database in chiaro `plaintext`,
    /// con `sqlcipher_export`. `destination` non deve esistere.
    static func exportEncrypted(from plaintext: URL, to destination: URL, key: String) throws {
        let queue = try DatabaseQueue(path: plaintext.path)
        defer { try? queue.close() }
        try queue.inDatabase { db in
            // Prima tutto nel file principale: con il WAL, l'export leggerebbe comunque i dati giusti,
            // ma il file in chiaro che resta dopo deve essere completo per il confronto.
            try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
            try db.execute(sql: "ATTACH DATABASE ? AS encrypted KEY ?", arguments: [destination.path, key])
            defer { try? db.execute(sql: "DETACH DATABASE encrypted") }
            try db.execute(sql: "SELECT sqlcipher_export('encrypted')")
        }
    }

    /// Controlla che il file cifrato sia integro e contenga le stesse tabelle con le stesse righe dell'originale.
    static func verify(encrypted: URL, key: String, matches plaintext: URL) throws {
        let expected = try rowCounts(at: plaintext, key: nil)
        let actual = try rowCounts(at: encrypted, key: key)
        guard !expected.isEmpty, actual == expected else { throw DatabaseEncryptionError.verificationFailed }
    }

    /// Righe di ogni tabella, dopo un `integrity_check` riuscito.
    private static func rowCounts(at url: URL, key: String?) throws -> [String: Int] {
        var configuration = Configuration()
        configuration.readonly = true
        if let key {
            configuration.prepareDatabase { db in
                try db.usePassphrase(key)
            }
        }
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        defer { try? queue.close() }
        return try queue.read { db in
            guard try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok" else {
                throw DatabaseEncryptionError.verificationFailed
            }
            let tables = try String.fetchAll(
                db,
                sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name"
            )
            var counts: [String: Int] = [:]
            for table in tables {
                counts[table] = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table.quotedDatabaseIdentifier)") ?? 0
            }
            return counts
        }
    }

    /// Copia cifrata e controllata di `plaintext`. Se il controllo non riesce, la copia non resta.
    static func encryptedCopy(of plaintext: URL, to destination: URL, key: String) throws {
        do {
            try exportEncrypted(from: plaintext, to: destination, key: key)
            try verify(encrypted: destination, key: key, matches: plaintext)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }
}
