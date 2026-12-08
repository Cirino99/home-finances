import Core
import Foundation
import GRDB
import Testing
@testable import Persistence

/// Prestazioni con molti dati (ANALISI-DB § 4): dieci anni di movimenti in un database cifrato su file,
/// come sul dispositivo. Ogni misura stampa il tempo e lo confronta con un limite largo, che segnala
/// solo un peggioramento evidente: i tempi assoluti dipendono dalla macchina.
///
/// Sono lenti da preparare, quindi non partono con gli altri test: si attivano con la variabile d'ambiente
/// `HF_PERFORMANCE=1`, in Xcode da Product › Scheme › Edit Scheme › Test › Arguments.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["HF_PERFORMANCE"] == "1"), .serialized)
struct PerformanceTests {
    /// Quanti dati: circa quanto registra in dieci anni chi usa l'app tutti i giorni, e oltre.
    enum Size {
        static let accounts = 10
        static let operations = 50_000
        static let transfers = 5_000
        static let instruments = 50
        /// Movimenti di asset per strumento: acquisti, vendite e trasferimenti tra due conti.
        static let assetEventsPerInstrument = 100
        static let days = 3_650
    }

    /// Limiti larghi: una lettura sopra il secondo, o una scrittura sopra i due, si nota usando l'app.
    enum Budget {
        static let read: Duration = .seconds(1)
        static let write: Duration = .seconds(2)
    }

    static let key = "x'" + String(repeating: "c3", count: 32) + "'"

    @Test func readsAndWritesWithTenYearsOfData() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "PerformanceTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let database = try AppDatabase.open(at: folder.appending(path: AppDatabase.fileName), encryptionKey: Self.key)
        defer { try? database.close() }
        try await database.seedIfNeeded(currency: "EUR")

        var report = Report()
        let ids = try await report.measure("Preparazione dei dati", budget: .seconds(60)) {
            try await database.writer.write { db in try DataGenerator.insert(in: db) }
        }

        // Storico.
        let firstPage = try await report.measure("Storico, prima pagina", budget: Budget.read) {
            try await database.writer.read { db in try GRDBMovementRepository.fetchMovements(MovementQuery(), in: db) }
        }
        #expect(firstPage.count == MovementQuery.defaultPageSize)
        let deepPage = try await report.measure("Storico, 20 pagine caricate", budget: Budget.read) {
            try await database.writer.read { db in
                try GRDBMovementRepository.fetchMovements(MovementQuery(limit: MovementQuery.defaultPageSize * 20), in: db)
            }
        }
        #expect(deepPage.count == MovementQuery.defaultPageSize * 20)
        _ = try await report.measure("Storico, filtro per conto", budget: Budget.read) {
            try await database.writer.read { db in
                try GRDBMovementRepository.fetchMovements(MovementQuery(accountID: ids.accounts[3]), in: db)
            }
        }
        _ = try await report.measure("Storico, filtro Investimenti", budget: Budget.read) {
            try await database.writer.read { db in
                try GRDBMovementRepository.fetchMovements(MovementQuery(kind: .investment), in: db)
            }
        }
        let found = try await report.measure("Storico, ricerca nella nota", budget: Budget.read) {
            try await database.writer.read { db in
                try GRDBMovementRepository.fetchMovements(MovementQuery(searchText: "nota 4242"), in: db)
            }
        }
        #expect(!found.isEmpty, "La nota cercata esiste")
        _ = try await report.measure("Storico, un mese", budget: Budget.read) {
            try await database.writer.read { db in
                try GRDBMovementRepository.fetchMovements(MovementQuery(period: YearMonth(year: 2026, month: 6).map(StatisticsPeriod.month)), in: db)
            }
        }

        // Saldi, asset, anagrafica.
        let balances = try await report.measure("Saldi e patrimonio dei conti", budget: Budget.read) {
            try await database.writer.read { db in try GRDBMovementRepository.fetchBalances(in: db) }
        }
        #expect(balances.count == Size.accounts)
        let holdings = try await report.measure("Posizioni di tutti gli asset", budget: Budget.read) {
            try await database.writer.read { db in try GRDBAssetRepository.fetchHoldings(in: db) }
        }
        #expect(holdings.count == Size.instruments * 2)
        let instruments = try await report.measure("Anagrafica degli strumenti", budget: Budget.read) {
            try #require(try await database.instruments.observeInstruments(includingArchived: true).firstValue())
        }
        #expect(instruments.count == Size.instruments)

        // Totali e grafici.
        let june = try #require(YearMonth(year: 2026, month: 6))
        _ = try await report.measure("Totali di un mese", budget: Budget.read) {
            try #require(try await database.operations.observeTotals(for: june).firstValue())
        }
        _ = try await report.measure("Mesi di un anno", budget: Budget.read) {
            try #require(try await database.operations.observeMonthlyTotals(year: 2026).firstValue())
        }
        let years = try await report.measure("Totali per anno", budget: Budget.read) {
            try #require(try await database.operations.observeYearlyTotals().firstValue())
        }
        #expect(years.count >= 10)

        // Scritture: ognuna ricontrolla le sue regole nella stessa transazione.
        let today = try #require(Day(string: "2026-12-31"))
        _ = try await report.measure("Nuova operazione", budget: Budget.write) {
            try await database.operations.create(OperationDraft(
                kind: .expense, amount: 1_000, date: today, accountID: ids.accounts[0], categoryID: ids.expenseCategory
            ))
        }
        _ = try await report.measure("Nuovo acquisto di un asset (ripercorre tutti i movimenti)", budget: Budget.write) {
            try await database.assets.createTrade(
                AssetTradeDraft(kind: .opening, quantity: AssetUnits.perUnit, amount: 10_000, date: today),
                for: ids.firstAsset
            )
        }

        report.print()
    }

    // MARK: Misure

    struct Report {
        private var lines: [(label: String, duration: Duration, budget: Duration)] = []

        mutating func measure<Value>(
            _ label: String,
            budget: Duration,
            _ body: () async throws -> Value
        ) async throws -> Value {
            let clock = ContinuousClock()
            let start = clock.now
            let value = try await body()
            let duration = clock.now - start
            lines.append((label, duration, budget))
            #expect(duration < budget, "\(label): \(duration), oltre il limite di \(budget)")
            return value
        }

        func print() {
            var text = "\nPrestazioni con \(Size.operations) operazioni, \(Size.transfers) trasferimenti, "
                + "\(Size.instruments * Size.assetEventsPerInstrument) movimenti di asset:\n"
            for line in lines {
                let milliseconds = Double(line.duration.components.seconds) * 1_000
                    + Double(line.duration.components.attoseconds) / 1e15
                text += "  " + line.label.padding(toLength: 60, withPad: " ", startingAt: 0)
                    + String(format: "%9.1f ms", milliseconds) + "\n"
            }
            Swift.print(text)
        }
    }
}

// MARK: Dati

/// Dati realistici e sempre uguali tra un'esecuzione e l'altra (generatore con seme fisso), scritti in SQL
/// in una sola transazione. I movimenti di asset seguono le quote possedute giorno per giorno, così nessuna
/// vendita o trasferimento supera il posseduto.
enum DataGenerator {
    struct IDs {
        let accounts: [AccountID]
        let expenseCategory: CategoryID
        let firstAsset: AssetID
    }

    /// Generatore lineare congruenziale: veloce e ripetibile.
    struct Random {
        private var state: UInt64 = 0x2545_F491_4F6C_DD1D

        mutating func next(_ upperBound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(upperBound))
        }
    }

    static let start = Day(year: 2017, month: 1, day: 1)!
    static let startDate = Date(timeIntervalSince1970: 1_483_228_800)

    /// I giorni dei dieci anni, calcolati una volta: `adding(days:)` avanza un giorno alla volta.
    static let dayStrings: [String] = {
        var days: [String] = []
        var current = start
        for _ in 0..<PerformanceTests.Size.days {
            days.append(current.string)
            current = current.adding(days: 1)
        }
        return days
    }()

    static func day(_ offset: Int) -> String {
        dayStrings[offset]
    }

    static func timestamp(_ sequence: Int) -> String {
        Timestamp.string(startDate.addingTimeInterval(TimeInterval(sequence)))
    }

    static func insert(in db: Database) throws -> IDs {
        var random = Random()
        var sequence = 0

        // Conti: quello iniziale più gli altri.
        var accounts = try String.fetchAll(db, sql: "SELECT id FROM account").map { AccountID(rawValue: UUID(uuidString: $0)!) }
        let insertAccount = try db.makeStatement(sql: """
            INSERT INTO account (id, name, currency, initial_balance, sort_order, created_at, updated_at)
            VALUES (?, ?, 'EUR', ?, ?, ?, ?)
            """)
        for index in accounts.count..<PerformanceTests.Size.accounts {
            let id = AccountID()
            sequence += 1
            try insertAccount.execute(arguments: [
                id.databaseValue, "Conto \(index + 1)", 1_000_000, index, timestamp(sequence), timestamp(sequence),
            ])
            accounts.append(id)
        }

        // Operazioni, con categorie del tipo giusto.
        let categories = try Row.fetchAll(db, sql: "SELECT id, kind FROM category")
        let expenses = categories.filter { ($0["kind"] as String) == "expense" }.map { $0["id"] as String }
        let incomes = categories.filter { ($0["kind"] as String) == "income" }.map { $0["id"] as String }
        let insertOperation = try db.makeStatement(sql: """
            INSERT INTO operation (id, kind, amount, currency, date, account_id, category_id, note, created_at, updated_at)
            VALUES (?, ?, ?, 'EUR', ?, ?, ?, ?, ?, ?)
            """)
        for index in 0..<PerformanceTests.Size.operations {
            let isIncome = random.next(10) == 0
            let category = isIncome ? incomes[random.next(incomes.count)] : expenses[random.next(expenses.count)]
            sequence += 1
            try insertOperation.execute(arguments: [
                UUID().uuidString, isIncome ? "income" : "expense", 100 + random.next(200_000),
                day(random.next(PerformanceTests.Size.days)), accounts[random.next(accounts.count)].databaseValue,
                category, index % 7 == 0 ? "nota \(index)" : nil, timestamp(sequence), timestamp(sequence),
            ])
        }

        // Trasferimenti tra due conti diversi.
        let insertTransfer = try db.makeStatement(sql: """
            INSERT INTO transfer (id, amount, currency, date, from_account_id, to_account_id, created_at, updated_at)
            VALUES (?, ?, 'EUR', ?, ?, ?, ?, ?)
            """)
        for _ in 0..<PerformanceTests.Size.transfers {
            let from = random.next(accounts.count)
            let to = (from + 1 + random.next(accounts.count - 1)) % accounts.count
            sequence += 1
            try insertTransfer.execute(arguments: [
                UUID().uuidString, 1_000 + random.next(100_000), day(random.next(PerformanceTests.Size.days)),
                accounts[from].databaseValue, accounts[to].databaseValue, timestamp(sequence), timestamp(sequence),
            ])
        }

        // Strumenti, ognuno in due conti, con prezzi mensili e movimenti che seguono le quote.
        let kinds: [AssetKind] = [.stock, .etf, .bond, .crypto, .commodity, .other]
        let insertInstrument = try db.makeStatement(sql: """
            INSERT INTO instrument (id, name, symbol, kind, currency, created_at, updated_at)
            VALUES (?, ?, ?, ?, 'EUR', ?, ?)
            """)
        let insertPosition = try db.makeStatement(sql: """
            INSERT INTO asset (id, account_id, instrument_id, sort_order, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)
            """)
        let insertPrice = try db.makeStatement(sql: """
            INSERT INTO instrument_price (instrument_id, date, price, source, updated_at) VALUES (?, ?, ?, 'manual', ?)
            """)
        let insertTrade = try db.makeStatement(sql: """
            INSERT INTO asset_trade (id, asset_id, kind, quantity, amount, date, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """)
        let insertAssetTransfer = try db.makeStatement(sql: """
            INSERT INTO asset_transfer (id, from_asset_id, to_asset_id, quantity, date, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """)
        var firstAsset: AssetID?
        let unit = Int(AssetUnits.perUnit)
        let step = PerformanceTests.Size.days / PerformanceTests.Size.assetEventsPerInstrument

        for index in 0..<PerformanceTests.Size.instruments {
            let instrument = InstrumentID()
            sequence += 1
            try insertInstrument.execute(arguments: [
                instrument.databaseValue, "Strumento \(index)", "SYM\(index)", kinds[index % kinds.count].rawValue,
                timestamp(sequence), timestamp(sequence),
            ])
            for month in 0..<120 {
                sequence += 1
                try insertPrice.execute(arguments: [
                    instrument.databaseValue, day(month * 30), (50 + random.next(100)) * unit, timestamp(sequence),
                ])
            }

            let owners = [accounts[index % accounts.count], accounts[(index + 3) % accounts.count]]
            var positions: [AssetID] = []
            for (order, account) in owners.enumerated() {
                let id = AssetID()
                sequence += 1
                try insertPosition.execute(arguments: [
                    id.databaseValue, account.databaseValue, instrument.databaseValue, index * 2 + order,
                    timestamp(sequence), timestamp(sequence),
                ])
                positions.append(id)
            }
            firstAsset = firstAsset ?? positions[0]

            // Un giorno diverso per ogni movimento: l'ordine è quello della data, senza ambiguità.
            var quantities = [0, 0]
            for event in 0..<PerformanceTests.Size.assetEventsPerInstrument {
                let date = day(event * step)
                sequence += 1
                let side = random.next(2)
                let choice = event < 2 ? -1 : random.next(10)
                if choice < 0 {
                    // I primi due: un carico di quote già possedute in ciascun conto.
                    let quantity = 100
                    quantities[event] += quantity
                    try insertTrade.execute(arguments: [
                        UUID().uuidString, positions[event].databaseValue, "opening", quantity * unit, quantity * 8_000,
                        date, timestamp(sequence), timestamp(sequence),
                    ])
                } else if choice < 5 {
                    let quantity = 1 + random.next(20)
                    quantities[side] += quantity
                    try insertTrade.execute(arguments: [
                        UUID().uuidString, positions[side].databaseValue, "buy", quantity * unit, quantity * 9_000,
                        date, timestamp(sequence), timestamp(sequence),
                    ])
                } else if choice < 9, quantities[side] > 1 {
                    let quantity = 1 + random.next(quantities[side] / 2)
                    quantities[side] -= quantity
                    try insertTrade.execute(arguments: [
                        UUID().uuidString, positions[side].databaseValue, "sell", quantity * unit, quantity * 10_000,
                        date, timestamp(sequence), timestamp(sequence),
                    ])
                } else if quantities[side] > 3 {
                    let quantity = 1 + random.next(quantities[side] / 4)
                    quantities[side] -= quantity
                    quantities[1 - side] += quantity
                    try insertAssetTransfer.execute(arguments: [
                        UUID().uuidString, positions[side].databaseValue, positions[1 - side].databaseValue,
                        quantity * unit, date, timestamp(sequence), timestamp(sequence),
                    ])
                }
            }
        }

        return IDs(
            accounts: accounts,
            expenseCategory: CategoryID(rawValue: UUID(uuidString: expenses[0])!),
            firstAsset: try #require(firstAsset)
        )
    }
}
