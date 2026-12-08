import Foundation
import Observation

/// Il patrimonio di un conto, o di tutti, con l'andamento degli ultimi mesi (MIGLIORIE-GRAFICHE C2): il riquadro di
/// Conti su iPhone e iPad (6 mesi), del dettaglio di un conto e del Riepilogo del Mac (12 mesi).
@MainActor
@Observable
public final class NetWorthModel {
    public let account: AccountID?
    public let monthCount: Int
    public let today: Day
    public private(set) var balances: [AccountBalance] = []
    public private(set) var history: BalanceHistory?
    public private(set) var hasLoaded = false
    public private(set) var loadFailed = false

    private let movements: any MovementRepository

    public init(
        account: AccountID? = nil,
        monthCount: Int,
        movements: any MovementRepository,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.account = account
        self.monthCount = monthCount
        self.movements = movements
        today = Day(containing: now, calendar: calendar)
    }

    /// I conti che contano: quello scelto, o tutti, archiviati compresi (§ 6.4).
    private var scope: [AccountBalance] {
        guard let account else { return balances }
        return balances.filter { $0.account.id == account }
    }

    public var liquidity: Int64 {
        AccountBalance.total(of: scope)
    }

    public var investments: Int64 {
        AccountBalance.totalAssets(of: scope)
    }

    /// Liquidità + asset: lo stesso numero di `AccountBalance.netWorth`.
    public var total: Int64 {
        liquidity + investments
    }

    public var hasAssets: Bool {
        scope.contains(where: \.hasAssets)
    }

    /// La valuta dell'app, unica in v1 (§ 6.1).
    public var currency: String? {
        balances.first?.account.currency
    }

    /// I punti del grafico fino al mese in corso e la variazione su `monthCount` mesi; `nil` finché non arriva.
    public var trend: NetWorthTrend? {
        history?.netWorthTrend(months: monthCount, through: today.yearMonth)
    }

    public func observeBalances() async {
        do {
            for try await value in movements.observeBalances() {
                balances = value
                hasLoaded = true
            }
        } catch {
            loadFailed = true
        }
    }

    public func observeHistory() async {
        do {
            for try await value in movements.observeBalanceHistory(account: account) {
                history = value
            }
        } catch {
            loadFailed = true
        }
    }
}
