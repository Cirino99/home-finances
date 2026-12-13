import Foundation

/// Le feature dipendono da questi protocolli, mai da GRDB (§ 4).
/// Le scritture sono `async`; le letture reattive emettono subito il valore attuale e poi ogni cambiamento.

public enum RepositoryError: Error, Equatable {
    case notFound
    /// Il tipo dell'operazione non coincide con quello della categoria (§ 6.2).
    case kindMismatch
    case nameEmpty
    /// Esiste già un conto con questo nome, o una categoria dello stesso tipo, senza distinguere maiuscole e minuscole.
    case nameInUse
    /// Serve sempre almeno un conto attivo su cui registrare le operazioni.
    case lastActiveAccount
    /// I due conti di un trasferimento hanno valute diverse.
    case currencyMismatch
}

public protocol OperationRepository: Sendable {
    @discardableResult
    func create(_ draft: OperationDraft) async throws -> FinanceOperation
    @discardableResult
    func update(_ id: OperationID, with draft: OperationDraft) async throws -> FinanceOperation
    func delete(_ id: OperationID) async throws
    func operation(_ id: OperationID) async throws -> FinanceOperation?

    func observeItem(_ id: OperationID) -> AsyncThrowingStream<OperationListItem?, any Error>
    func observeItems(_ query: OperationQuery) -> AsyncThrowingStream<[OperationListItem], any Error>
    /// Ultime operazioni in assoluto, per data e poi per creazione.
    func observeRecent(limit: Int) -> AsyncThrowingStream<[OperationListItem], any Error>
    func observeTotals(for month: YearMonth) -> AsyncThrowingStream<PeriodTotals, any Error>
    /// Mesi con almeno un'operazione, dal più recente; solo di `year` se indicato. Con `includingInvestments` anche
    /// acquisti (tra le uscite) e vendite (tra le entrate) di asset, come i totali del § 6.4; senza, come le
    /// Statistiche con "Includi investimenti" spento (MIGLIORIE-GRAFICHE S4).
    func observeMonthlyTotals(year: Int?, includingInvestments: Bool) -> AsyncThrowingStream<[MonthTotals], any Error>
    /// Anni con almeno un'operazione, dal più recente; `includingInvestments` come per i mesi.
    func observeYearlyTotals(includingInvestments: Bool) -> AsyncThrowingStream<[YearTotals], any Error>
    /// Entrate e uscite del periodo per categoria, dalla più alta (§ 8.10). Solo le categorie con almeno
    /// un'operazione nel periodo; acquisti e vendite di asset in due righe senza categoria. Con più intervalli
    /// i totali sono la somma su tutti, come serve alla media del confronto (MIGLIORIE-GRAFICHE G2, S3).
    func observeCategoryTotals(in ranges: [DayRange]) -> AsyncThrowingStream<[CategoryTotal], any Error>
    /// Numero di operazioni per categoria dal giorno `since` compreso: ordina le categorie più usate
    /// dell'inserimento rapido (MIGLIORIE-GRAFICHE G3). Le categorie senza operazioni non ci sono.
    func categoryUsage(since: Day) async throws -> [CategoryID: Int]
}

public protocol CategoryRepository: Sendable {
    @discardableResult
    func create(name: String, kind: OperationKind, symbol: String, color: CategoryColor) async throws -> OperationCategory
    /// Il tipo non cambia: le operazioni collegate devono restare coerenti.
    func update(_ id: CategoryID, name: String, symbol: String, color: CategoryColor) async throws
    func setArchived(_ id: CategoryID, isArchived: Bool) async throws
    /// L'ordine dell'array diventa `sort_order`.
    func reorder(_ ids: [CategoryID]) async throws
    /// Cancella la categoria, o la archivia se ha operazioni collegate.
    func remove(_ id: CategoryID) async throws -> RemovalOutcome

    func observeCategories(includingArchived: Bool) -> AsyncThrowingStream<[OperationCategory], any Error>
}

public protocol AccountRepository: Sendable {
    @discardableResult
    func create(
        name: String, currency: String, initialBalance: Int64, kind: AccountKind, color: CategoryColor
    ) async throws -> Account
    func update(_ id: AccountID, name: String, initialBalance: Int64, kind: AccountKind, color: CategoryColor) async throws
    /// Lancia `lastActiveAccount` se si archivia l'ultimo conto attivo.
    func setArchived(_ id: AccountID, isArchived: Bool) async throws
    /// L'ordine dell'array diventa `sort_order`.
    func reorder(_ ids: [AccountID]) async throws
    /// Cancella il conto, o lo archivia se ha operazioni o trasferimenti collegati.
    /// Lancia `lastActiveAccount` se è l'ultimo conto attivo.
    func remove(_ id: AccountID) async throws -> RemovalOutcome

    func observeAccounts(includingArchived: Bool) -> AsyncThrowingStream<[Account], any Error>
}

public extension AccountRepository {
    /// Un conto corrente, con il colore del tipo: il caso più comune, e quello dei test.
    @discardableResult
    func create(name: String, currency: String, initialBalance: Int64) async throws -> Account {
        try await create(
            name: name, currency: currency, initialBalance: initialBalance,
            kind: .checking, color: AccountKind.checking.defaultColor
        )
    }
}

/// Trasferimenti tra conti (§ 8.8).
public protocol TransferRepository: Sendable {
    /// Lancia `TransferDraftError` se la bozza non è valida, `RepositoryError.notFound` se un conto non esiste,
    /// `RepositoryError.currencyMismatch` se i conti hanno valute diverse.
    @discardableResult
    func create(_ draft: TransferDraft) async throws -> AccountTransfer
    @discardableResult
    func update(_ id: TransferID, with draft: TransferDraft) async throws -> AccountTransfer
    func delete(_ id: TransferID) async throws
    func transfer(_ id: TransferID) async throws -> AccountTransfer?

    func observeItem(_ id: TransferID) -> AsyncThrowingStream<TransferListItem?, any Error>
}

/// Asset nei conti e i loro movimenti (§ 8.9).
///
/// Ogni scrittura di un movimento controlla, nella stessa transazione, che un acquisto non superi la liquidità
/// del conto e che nessuna vendita superi la quantità posseduta in quel momento, anche dopo la modifica o
/// l'eliminazione di un movimento passato (§ 6.2). Gli errori sono `AssetTradeError` e `AssetDraftError`.
public protocol AssetRepository: Sendable {
    /// Crea un asset nel conto e, se c'è, il suo primo movimento, nella stessa transazione: se il movimento
    /// non è valido, l'asset non resta.
    @discardableResult
    func createAsset(_ draft: AssetDraft, in account: AccountID, firstTrade: AssetTradeDraft?) async throws -> Asset
    /// Come `createAsset(_:in:firstTrade:)`, per uno strumento già nell'anagrafica (PIANO-ANAGRAFICA-ASSET § 2.6):
    /// la posizione nel conto, creata se non c'è, e il primo movimento. Lancia `InstrumentError.archived`
    /// per uno strumento archiviato e `InstrumentError.currencyMismatch` se la valuta non è quella del conto.
    @discardableResult
    func createAsset(instrument: InstrumentID, in account: AccountID, firstTrade: AssetTradeDraft?) async throws -> Asset
    func updateAsset(_ id: AssetID, with draft: AssetDraft) async throws
    /// Prezzo per unità con 8 decimali, ≥ 0.
    func updatePrice(_ id: AssetID, price: Int64, date: Day) async throws
    func setArchived(_ id: AssetID, isArchived: Bool) async throws
    /// Cancella l'asset, o lo archivia se ha movimenti.
    func remove(_ id: AssetID) async throws -> RemovalOutcome

    /// Dopo un acquisto o una vendita, il prezzo attuale diventa quello del movimento, se è più recente (§ 8.9).
    @discardableResult
    func createTrade(_ draft: AssetTradeDraft, for asset: AssetID) async throws -> AssetTrade
    @discardableResult
    func updateTrade(_ id: AssetTradeID, with draft: AssetTradeDraft) async throws -> AssetTrade
    func deleteTrade(_ id: AssetTradeID) async throws

    /// Asset di un conto nell'ordine scelto, con la posizione.
    func observeHoldings(account: AccountID, includingArchived: Bool) -> AsyncThrowingStream<[AssetHolding], any Error>
    func observeHolding(_ id: AssetID) -> AsyncThrowingStream<AssetHolding?, any Error>
    /// Movimenti di un asset, dal più recente.
    func observeTrades(asset: AssetID) -> AsyncThrowingStream<[AssetTradeListItem], any Error>
    func observeTrade(_ id: AssetTradeID) -> AsyncThrowingStream<AssetTradeListItem?, any Error>

    // Trasferimenti di asset tra conti (PIANO-ASSET § 5). Stessi controlli dei movimenti: nessuna uscita
    // oltre le quote possedute in quel momento, anche dopo una modifica o un'eliminazione.

    /// Sposta `draft.quantity` quote di `asset` sulla destinazione, che dev'essere in un altro conto con la
    /// stessa valuta. Un asset nuovo si crea nella stessa transazione, copia dell'origine. Lancia
    /// `AssetTransferError`, `AssetTradeError` o `RepositoryError.notFound`.
    @discardableResult
    func createTransfer(_ draft: AssetTransferDraft, from asset: AssetID, to destination: AssetTransferDestination) async throws -> AssetTransfer
    /// Cambiano quantità, data e nota; i due asset restano quelli.
    @discardableResult
    func updateTransfer(_ id: AssetTransferID, with draft: AssetTransferDraft) async throws -> AssetTransfer
    func deleteTransfer(_ id: AssetTransferID) async throws

    /// Trasferimenti in cui l'asset è origine o destinazione, dal più recente.
    func observeTransfers(asset: AssetID) -> AsyncThrowingStream<[AssetTransferListItem], any Error>
    func observeTransfer(_ id: AssetTransferID) -> AsyncThrowingStream<AssetTransferListItem?, any Error>
}

/// Letture che uniscono operazioni e trasferimenti: elenchi dei movimenti e saldi dei conti (§ 6.3).
public protocol MovementRepository: Sendable {
    /// Ordinati per data, poi per creazione, poi per id: l'ordine resta stabile tra le pagine.
    func observeMovements(_ query: MovementQuery) -> AsyncThrowingStream<[MovementListItem], any Error>
    /// Saldi di tutti i conti, archiviati compresi, nell'ordine dei conti.
    func observeBalances() -> AsyncThrowingStream<[AccountBalance], any Error>
    /// Il giorno del primo movimento registrato, di qualunque tipo; `nil` senza movimenti. Da lì parte lo
    /// storico per la media del confronto (MIGLIORIE-GRAFICHE, `docs/CONFRONTO-MEDIA.md`).
    func observeFirstMovementDay() -> AsyncThrowingStream<Day?, any Error>
    /// La liquidità di un conto movimento per movimento, per la colonna Saldo e per i saldi a fine mese
    /// (MIGLIORIE-GRAFICHE M5), con i suoi asset, i loro movimenti e i prezzi per valutarli a fine mese (C2).
    /// Con `account` `nil` tutti i conti, archiviati compresi: i trasferimenti tra conti non cambiano il totale.
    /// `nil` se il conto non c'è.
    func observeBalanceHistory(account: AccountID?) -> AsyncThrowingStream<BalanceHistory?, any Error>
    /// Entrate − uscite per giorno dei movimenti di `query`, di tutte le pagine (MIGLIORIE-GRAFICHE G4): operazioni
    /// e acquisti e vendite di asset; i trasferimenti solo con il filtro per conto, con il segno visto dal conto.
    /// `limit` e `offset` non contano.
    func observeDayTotals(_ query: MovementQuery) -> AsyncThrowingStream<[Day: Int64], any Error>
    /// I mesi con almeno un movimento, dal più recente: le scelte del filtro Periodo (G4).
    func observeMovementMonths() -> AsyncThrowingStream<[YearMonth], any Error>
}

public extension MovementRepository {
    /// Ultimi movimenti in assoluto, oppure di un conto (§ 8.2, § 8.7).
    func observeRecentMovements(limit: Int, account: AccountID? = nil) -> AsyncThrowingStream<[MovementListItem], any Error> {
        observeMovements(MovementQuery(accountID: account, limit: limit))
    }

    /// Tutti i movimenti, per l'export CSV.
    func allMovements() async throws -> [MovementListItem] {
        try await observeMovements(MovementQuery(limit: .max)).currentValue()
    }
}

public extension AsyncThrowingStream where Failure == any Error {
    /// Il valore attuale: le letture reattive dei repository lo emettono subito, prima dei cambiamenti.
    /// Lancia `CancellationError` se la lettura finisce senza emettere nulla.
    func currentValue() async throws -> Element {
        for try await value in self {
            return value
        }
        throw CancellationError()
    }
}

/// Anagrafica degli strumenti e storico dei prezzi (PIANO-ANAGRAFICA-ASSET). Gli errori sono
/// `InstrumentError`, `AssetDraftError` e `RepositoryError.notFound`.
public protocol InstrumentRepository: Sendable {
    /// Lancia `InstrumentError.alreadyExists` se un altro strumento ha lo stesso nome e lo stesso simbolo.
    @discardableResult
    func createInstrument(_ draft: InstrumentDraft) async throws -> Instrument
    /// Nome, simbolo e tipo cambiano per tutti i conti che hanno lo strumento.
    func updateInstrument(_ id: InstrumentID, with draft: InstrumentDraft) async throws
    func setArchived(_ id: InstrumentID, isArchived: Bool) async throws
    /// Cancella lo strumento, o lo archivia se un conto ne ha una posizione.
    func removeInstrument(_ id: InstrumentID) async throws -> RemovalOutcome

    /// Prezzo inserito a mano per un giorno: sostituisce quello già presente in quel giorno. Per unità, 8 decimali, ≥ 0.
    func setPrice(_ id: InstrumentID, price: Int64, date: Day) async throws
    /// Toglie il prezzo manuale di un giorno: se quel giorno ha acquisti o vendite, torna il loro prezzo.
    func deleteManualPrice(_ id: InstrumentID, date: Day) async throws

    /// Strumenti in ordine di nome, con prezzo attuale e posizioni messe insieme.
    func observeInstruments(includingArchived: Bool) -> AsyncThrowingStream<[InstrumentSummary], any Error>
    func observeInstrument(_ id: InstrumentID) -> AsyncThrowingStream<InstrumentSummary?, any Error>
    /// Storico dei prezzi, dal più recente.
    func observePrices(_ id: InstrumentID) -> AsyncThrowingStream<[InstrumentPrice], any Error>
    /// Le posizioni dello strumento nei conti, con la loro quantità e il loro prezzo medio.
    func observePositions(_ id: InstrumentID) -> AsyncThrowingStream<[AssetHolding], any Error>
}

/// Elimina un movimento di qualunque tipo dal suo repository: lo usano tutti gli elenchi dei movimenti
/// (PIANO-GRAFICA § 2.5).
public struct MovementDeleter: Sendable {
    private let operations: any OperationRepository
    private let transfers: any TransferRepository
    private let assets: any AssetRepository

    public init(operations: any OperationRepository, transfers: any TransferRepository, assets: any AssetRepository) {
        self.operations = operations
        self.transfers = transfers
        self.assets = assets
    }

    public func delete(_ id: MovementID) async throws {
        switch id {
        case .operation(let id): try await operations.delete(id)
        case .transfer(let id): try await transfers.delete(id)
        case .assetTrade(let id): try await assets.deleteTrade(id)
        case .assetTransfer(let id): try await assets.deleteTransfer(id)
        }
    }

    /// Il testo dell'avviso dopo un'eliminazione non riuscita: dice cosa fare quando l'eliminazione
    /// lascerebbe una vendita oltre il posseduto.
    public static func failureMessage(for error: any Error, of id: MovementID) -> String {
        guard case .insufficientQuantity = error as? AssetTradeError else {
            return String(localized: "Riprova.")
        }
        switch id {
        case .assetTransfer:
            return String(localized: "Le quote ricevute sono già state vendute o spostate. Elimina prima quei movimenti.")
        default:
            return String(localized: "Senza questo movimento, una vendita successiva supererebbe la quantità posseduta. Elimina prima la vendita.")
        }
    }
}

public extension OperationRepository {
    /// Con acquisti e vendite di asset, come i totali di Home e dei segmenti Mesi e Anni (§ 6.4).
    func observeMonthlyTotals(year: Int?) -> AsyncThrowingStream<[MonthTotals], any Error> {
        observeMonthlyTotals(year: year, includingInvestments: true)
    }

    /// Con acquisti e vendite di asset, come i totali del segmento Anni (§ 6.4).
    func observeYearlyTotals() -> AsyncThrowingStream<[YearTotals], any Error> {
        observeYearlyTotals(includingInvestments: true)
    }

    /// Totali per categoria di un mese o di un anno (§ 8.10).
    func observeCategoryTotals(for period: StatisticsPeriod) -> AsyncThrowingStream<[CategoryTotal], any Error> {
        observeCategoryTotals(in: [period.range])
    }
}
