import Core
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
    private(set) var hasLoaded = false
    private(set) var loadFailed = false

    private let movements: any MovementRepository

    init(movements: any MovementRepository) {
        self.movements = movements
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
}

/// Dettaglio di un conto: liquidità, asset e ultime movimentazioni (§ 8.7).
@MainActor
@Observable
final class AccountDetailModel {
    static let recentLimit = 5

    let accountID: AccountID
    private(set) var balance: AccountBalance?
    private(set) var recent: [MovementListItem] = []
    private(set) var holdings: [AssetHolding] = []
    private(set) var hasLoadedBalance = false
    private(set) var hasLoadedRecent = false
    private(set) var hasLoadedHoldings = false
    private(set) var loadFailed = false
    private var activeAccountCount = 0

    private let movements: any MovementRepository
    private let assets: (any AssetRepository)?

    init(accountID: AccountID, movements: any MovementRepository, assets: (any AssetRepository)? = nil) {
        self.accountID = accountID
        self.movements = movements
        self.assets = assets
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

    func observeRecent() async {
        do {
            for try await value in movements.observeRecentMovements(limit: Self.recentLimit, account: accountID) {
                recent = value
                hasLoadedRecent = true
            }
        } catch {
            loadFailed = true
        }
    }
}
