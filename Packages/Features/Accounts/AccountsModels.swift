import Core
import DesignSystem
import Foundation
import Observation

/// Repository usati dal tab Conti.
struct AccountsRepositories {
    let operations: any OperationRepository
    let transfers: any TransferRepository
    let movements: any MovementRepository
    let assets: any AssetRepository
    let instruments: any InstrumentRepository

    var deleter: MovementDeleter {
        MovementDeleter(operations: operations, transfers: transfers, assets: assets)
    }
}

/// Saldo totale e saldi dei conti (§ 8.7). Si aggiornano da soli dopo ogni movimento.
@MainActor
@Observable
final class AccountsModel {
    private(set) var balances: [AccountBalance] = []
    /// L'anagrafica degli strumenti, per la sezione Investimenti (MIGLIORIE-GRAFICHE C4).
    private(set) var instrumentSummaries: [InstrumentSummary] = []
    private(set) var hasLoaded = false
    private(set) var loadFailed = false

    private let movements: any MovementRepository
    private let instruments: (any InstrumentRepository)?

    init(movements: any MovementRepository, instruments: (any InstrumentRepository)? = nil) {
        self.movements = movements
        self.instruments = instruments
    }

    /// Conti attivi, nell'ordine scelto in Gestisci conti.
    var activeBalances: [AccountBalance] {
        balances.filter { !$0.account.isArchived }
    }

    /// Conti archiviati su cui resta qualcosa, liquidità o asset: ci sono ancora (§ 6.4).
    var archivedBalances: [AccountBalance] {
        balances.filter { $0.account.isArchived && ($0.balance != 0 || $0.hasAssets) }
    }

    /// Liquidità di tutti i conti, archiviati compresi.
    var total: Int64 {
        AccountBalance.total(of: balances)
    }

    /// Valore degli asset di tutti i conti.
    var totalAssets: Int64 {
        AccountBalance.totalAssets(of: balances)
    }

    /// Liquidità + asset di tutti i conti (§ 8.7).
    var netWorth: Int64 {
        AccountBalance.totalNetWorth(of: balances)
    }

    /// Con almeno un asset la card mostra il patrimonio; senza, il saldo totale di sempre.
    var hasAssets: Bool {
        balances.contains(where: \.hasAssets)
    }

    var currency: String? {
        balances.first?.account.currency
    }

    // MARK: Investimenti (C4)

    /// Strumenti dell'anagrafica non archiviati: il numero accanto a "Strumenti".
    var instrumentCount: Int {
        instrumentSummaries.count { !$0.instrument.isArchived }
    }

    /// Gli strumenti posseduti, archiviati compresi: le loro quote restano nel patrimonio.
    private var ownedInstruments: [InstrumentSummary] {
        instrumentSummaries.filter(\.isOpen)
    }

    /// Profitto o perdita non realizzati: valore attuale meno costo di carico. Uno strumento senza prezzo
    /// vale il suo costo e non sposta il risultato.
    var investmentGain: Int64 {
        ownedInstruments.reduce(0) { $0 + $1.value - $1.costBasisMinorUnits }
    }

    /// Lo stesso sul costo di carico: 0,094 per +9,4%. `nil` senza costo.
    var investmentGainFraction: Double? {
        let cost = ownedInstruments.reduce(0) { $0 + $1.costBasisMinorUnits }
        return cost > 0 ? Double(investmentGain) / Double(cost) : nil
    }

    /// Servono almeno due conti attivi (§ 8.7).
    var canTransfer: Bool {
        activeBalances.count >= 2
    }

    func observeBalances() async {
        do {
            for try await value in movements.observeBalances() {
                balances = value
                hasLoaded = true
            }
        } catch {
            loadFailed = true
        }
    }

    func observeInstruments() async {
        guard let instruments else { return }
        do {
            for try await value in instruments.observeInstruments(includingArchived: true) {
                instrumentSummaries = value
            }
        } catch {
            loadFailed = true
        }
    }
}

/// Dettaglio di un conto: liquidità e asset (§ 8.7). I movimenti sono in `AccountMovementsModel`.
@MainActor
@Observable
final class AccountDetailModel {
    let accountID: AccountID
    private(set) var balance: AccountBalance?
    private(set) var holdings: [AssetHolding] = []
    private(set) var hasLoadedBalance = false
    private(set) var hasLoadedHoldings = false
    private(set) var loadFailed = false
    private var activeAccountCount = 0

    /// Entrate e uscite del conto nel mese in corso, sotto il grafico del saldo (MIGLIORIE-GRAFICHE C2).
    private(set) var monthTotals: MovementTotals?
    let today: Day

    private let movements: any MovementRepository
    private let assets: (any AssetRepository)?

    init(
        accountID: AccountID,
        movements: any MovementRepository,
        assets: (any AssetRepository)? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.accountID = accountID
        self.movements = movements
        self.assets = assets
        today = Day(containing: now, calendar: calendar)
    }

    /// Asset posseduti e non archiviati, nell'ordine in cui sono stati aggiunti (§ 8.9).
    var openHoldings: [AssetHolding] {
        holdings.filter { $0.position.isOpen && !$0.asset.isArchived }
    }

    /// Venduti del tutto o archiviati: dietro "Mostra chiusi".
    var closedHoldings: [AssetHolding] {
        holdings.filter { !$0.position.isOpen || $0.asset.isArchived }
    }

    /// Come "Trasferisci": su un conto archiviato non si compra.
    var showsAssetActions: Bool {
        showsTransferButton
    }

    /// Il conto non esiste più, per esempio è stato cancellato mentre era aperto.
    var isMissing: Bool {
        hasLoadedBalance && balance == nil
    }

    /// Da un conto archiviato non si trasferisce: l'editor propone solo conti attivi (§ 8.8).
    var showsTransferButton: Bool {
        balance.map { !$0.account.isArchived } ?? false
    }

    var canTransfer: Bool {
        activeAccountCount >= 2
    }

    func observeBalance() async {
        do {
            for try await value in movements.observeBalances() {
                balance = value.first { $0.account.id == accountID }
                activeAccountCount = value.count(where: { !$0.account.isArchived })
                hasLoadedBalance = true
            }
        } catch {
            loadFailed = true
        }
    }

    /// I movimenti del conto nel mese in corso; i trasferimenti non contano tra entrate e uscite.
    func observeMonthTotals() async {
        let query = MovementQuery(period: .month(today.yearMonth), accountID: accountID, limit: .max)
        do {
            for try await value in movements.observeMovements(query) {
                monthTotals = MovementTotals(value)
            }
        } catch {
            loadFailed = true
        }
    }

    func observeHoldings() async {
        guard let assets else { return }
        do {
            for try await value in assets.observeHoldings(account: accountID, includingArchived: true) {
                holdings = value
                hasLoadedHoldings = true
            }
        } catch {
            loadFailed = true
        }
    }
}

/// I movimenti di un conto (MIGLIORIE-GRAFICHE C1): nel dettaglio gli ultimi `detailLimit` del filtro scelto,
/// in "Mostra tutti" tutti, a pagine. Raggruppati per mese, dal più recente.
@MainActor
@Observable
final class AccountMovementsModel {
    /// I filtri a pillola: Tutti, Entrate, Uscite, Trasferimenti.
    enum Filter: Hashable, CaseIterable {
        case all
        case income
        case expense
        case transfers

        init(_ kind: MovementKind?) {
            switch kind {
            case .income: self = .income
            case .expense: self = .expense
            case .transfer: self = .transfers
            case .investment, nil: self = .all
            }
        }

        /// Il tipo da passare alla lettura; `nil` per tutti, acquisti e vendite di asset compresi.
        var kind: MovementKind? {
            switch self {
            case .all: nil
            case .income: .income
            case .expense: .expense
            case .transfers: .transfer
            }
        }
    }

    /// Movimenti mostrati nel dettaglio del conto, prima di "Mostra tutti".
    static let detailLimit = 10

    let accountID: AccountID
    var filter: Filter {
        didSet { pager.filter = Self.query(account: accountID, filter: filter) }
    }

    /// Pagine e lettura, in comune con lo Storico.
    private let pager: MovementPager

    init(
        accountID: AccountID,
        filter: Filter = .all,
        movements: any MovementRepository,
        pageSize: Int = MovementQuery.defaultPageSize
    ) {
        self.accountID = accountID
        self.filter = filter
        pager = MovementPager(filter: Self.query(account: accountID, filter: filter), movements: movements, pageSize: pageSize)
    }

    private static func query(account: AccountID, filter: Filter) -> MovementQuery {
        MovementQuery(kind: filter.kind, accountID: account)
    }

    /// La vista riavvia la lettura quando cambia: filtro o numero di pagine.
    var query: MovementQuery {
        pager.query
    }

    var items: [MovementListItem] {
        pager.items
    }

    var hasLoaded: Bool {
        pager.hasLoaded
    }

    var loadFailed: Bool {
        pager.loadFailed
    }

    /// Una sezione per mese: "Dicembre 2026".
    var sections: [MovementSection<YearMonth>] {
        items.sections(by: \.date.yearMonth)
    }

    var hasMore: Bool {
        pager.hasMore
    }

    func loadMore() {
        pager.loadMore()
    }

    func observe() async {
        await pager.observe()
    }
}

/// L'estratto conto del Mac (MIGLIORIE-GRAFICHE M5): i movimenti del conto a pagine, con la ricerca nel conto e il
/// saldo dopo ogni movimento; il valore del conto a fine mese degli ultimi 12 mesi (C2); entrate e uscite del mese; quanti
/// movimenti ha il conto.
@MainActor
@Observable
final class AccountLedgerModel {
    static let pageSize = 200
    static let chartMonthCount = 12

    let accountID: AccountID
    let today: Day
    var searchText = "" {
        didSet { pager.filter = Self.query(account: accountID, searchText: searchText) }
    }
    private(set) var history: BalanceHistory?
    private(set) var monthTotals: MovementTotals?
    private(set) var movementCount = 0
    private(set) var otherLoadFailed = false

    private let pager: MovementPager
    private let movements: any MovementRepository

    init(
        accountID: AccountID,
        movements: any MovementRepository,
        now: Date = Date(),
        calendar: Calendar = .current,
        pageSize: Int = AccountLedgerModel.pageSize,
        searchDelay: Duration = .milliseconds(300)
    ) {
        self.accountID = accountID
        self.movements = movements
        today = Day(containing: now, calendar: calendar)
        pager = MovementPager(
            filter: Self.query(account: accountID, searchText: ""),
            movements: movements,
            pageSize: pageSize,
            searchDelay: searchDelay
        )
    }

    private static func query(account: AccountID, searchText: String) -> MovementQuery {
        MovementQuery(searchText: searchText, accountID: account)
    }

    var query: MovementQuery { pager.query }
    var items: [MovementListItem] { pager.items }
    var hasLoaded: Bool { pager.hasLoaded }
    var hasMore: Bool { pager.hasMore }
    var loadFailed: Bool { pager.loadFailed || otherLoadFailed }

    func loadMore() {
        pager.loadMore()
    }

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// La colonna Saldo: il saldo subito dopo il movimento; `nil` per uno che non cambia la liquidità.
    func balance(after movement: MovementID) -> Int64? {
        history?.balance(after: movement)
    }

    /// I punti del grafico: liquidità e valore degli asset a fine mese degli ultimi 12 mesi, fino al mese in corso
    /// (MIGLIORIE-GRAFICHE C2).
    var chartPoints: [MonthNetWorth] {
        history?.monthEndNetWorth(count: Self.chartMonthCount, through: today.yearMonth) ?? []
    }

    // MARK: Letture

    func observeItems() async {
        await pager.observe()
    }

    func observeHistory() async {
        do {
            for try await value in movements.observeBalanceHistory(account: accountID) {
                history = value
            }
        } catch {
            otherLoadFailed = true
        }
    }

    /// Entrate e uscite del mese in corso e il numero di movimenti del conto, da una sola lettura.
    func observeSummary() async {
        do {
            for try await value in movements.observeMovements(MovementQuery(accountID: accountID, limit: .max)) {
                movementCount = value.count
                monthTotals = MovementTotals(value.filter { $0.date.yearMonth == today.yearMonth })
            }
        } catch {
            otherLoadFailed = true
        }
    }
}
