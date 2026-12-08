#if os(macOS)
import AccountsFeature
import Core
import DesignSystem
import HistoryFeature
import HomeFeature
import OperationEditorFeature
import Persistence
import SwiftUI

/// Voci della sidebar del Mac (MIGLIORIE-GRAFICHE M1).
enum MacSection: Hashable {
    case summary
    case movements
    case statistics
    case account(AccountID)
    case instruments
}

/// La finestra principale del Mac (MIGLIORIE-GRAFICHE M1): una sidebar con le sezioni, i conti con il loro saldo,
/// gli strumenti e il patrimonio in fondo; al centro la voce scelta. Al posto dei tab dell'iPhone.
///
/// La selezione non ha uno stato suo: si legge e si scrive nel router (tab, segmento dello Storico, percorso di
/// Conti), così ⌘1/⌘2/⌘3, "Tutte" in Home e le altre scorciatoie del router portano alla voce giusta.
struct MacMainView: View {
    let database: AppDatabase
    @Bindable var router: AppRouter
    @State private var balances: [AccountBalance] = []
    @AppStorage("macSidebarShowsArchived") private var showsArchived = false

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
        } detail: {
            detail
        }
        .task {
            do {
                for try await value in database.movements.observeBalances() {
                    balances = value
                }
            } catch {
                balances = []
            }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: selection) {
            Label("Riepilogo", systemImage: "house")
                .tag(MacSection.summary)
            Label("Movimenti", systemImage: "list.bullet.rectangle")
                .tag(MacSection.movements)
            Label("Statistiche", systemImage: "chart.bar.xaxis")
                .tag(MacSection.statistics)

            Section("Conti") {
                ForEach(activeBalances) { balance in
                    accountRow(balance)
                }
            }
            if !archivedBalances.isEmpty {
                Section("Archiviati", isExpanded: $showsArchived) {
                    ForEach(archivedBalances) { balance in
                        accountRow(balance)
                    }
                }
            }
            Section("Investimenti") {
                Label("Strumenti", systemImage: "chart.line.uptrend.xyaxis")
                    .tag(MacSection.instruments)
            }
        }
        .listStyle(.sidebar)
        .contextMenu(forSelectionType: MacSection.self) { sections in
            // Le stesse azioni del menu Conto e dell'inspector del conto (M5).
            if sections.count == 1, case .account(let id)? = sections.first {
                Button("Modifica conto…") { router.accountAction = .edit(id) }
                Button("Trasferisci…") { router.newTransfer(from: id) }
                Button("Rimuovi conto…", role: .destructive) { router.accountAction = .remove(id) }
                Divider()
                Button("Gestisci conti…") { router.isAccountManagementPresented = true }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            netWorthFooter
        }
    }

    private func accountRow(_ balance: AccountBalance) -> some View {
        HStack {
            // Il simbolo del tipo nel colore del conto (MIGLIORIE-GRAFICHE C3).
            Label {
                Text(balance.account.name)
                    .lineLimit(1)
            } icon: {
                Image(systemName: balance.account.kind.symbol)
                    .foregroundStyle(balance.account.color.color)
            }
            Spacer()
            Text(MoneyFormat.string(minorUnits: balance.netWorth, currency: balance.account.currency))
                .monospacedDigit()
                .foregroundStyle(balance.netWorth < 0 ? Color.expense : Color.secondary)
                .lineLimit(1)
        }
        .tag(MacSection.account(balance.account.id))
        .accessibilityElement(children: .combine)
    }

    /// Il patrimonio in fondo alla sidebar; senza asset, il saldo totale (§ 8.7).
    @ViewBuilder
    private var netWorthFooter: some View {
        if let currency = balances.first?.account.currency {
            let hasAssets = balances.contains(where: \.hasAssets)
            let amount = hasAssets ? AccountBalance.totalNetWorth(of: balances) : AccountBalance.total(of: balances)
            VStack(spacing: 0) {
                Divider()
                // Un clic apre il riquadro Patrimonio del Riepilogo, con l'andamento (MIGLIORIE-GRAFICHE C2).
                Button(action: router.showNetWorth) {
                    HStack {
                        Text(hasAssets ? "Patrimonio" : "Saldo totale")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(MoneyFormat.string(minorUnits: amount, currency: currency, signed: true))
                            .monospacedDigit()
                            .fontWeight(.semibold)
                            .foregroundStyle(amount < 0 ? Color.expense : Color.primary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Mostra l'andamento nel Riepilogo")
                .help("Mostra l'andamento nel Riepilogo")
            }
        }
    }

    /// Conti attivi, nell'ordine scelto in Gestisci conti.
    private var activeBalances: [AccountBalance] {
        balances.filter { !$0.account.isArchived }
    }

    /// Conti archiviati su cui resta qualcosa, liquidità o asset, come nel tab Conti (§ 8.7).
    private var archivedBalances: [AccountBalance] {
        balances.filter { $0.account.isArchived && ($0.balance != 0 || $0.hasAssets) }
    }

    // MARK: Selezione

    private var selection: Binding<MacSection?> {
        Binding(
            get: { section },
            set: { newValue in
                if let newValue { select(newValue) }
            }
        )
    }

    /// La voce che corrisponde allo stato del router.
    private var section: MacSection? {
        switch router.selectedTab {
        case .home:
            .summary
        case .history:
            router.historySegment == .statistics ? .statistics : .movements
        case .accounts:
            switch router.accountsPath.first {
            case .account(let id): .account(id)
            case .instruments: .instruments
            default: nil
            }
        }
    }

    private func select(_ newSection: MacSection) {
        guard newSection != section else { return }
        switch newSection {
        case .summary:
            router.selectedTab = .home
        case .movements:
            router.selectedTab = .history
            if router.historySegment == .statistics {
                router.historySegment = .operations
            }
            router.historyPath = []
        case .statistics:
            router.selectedTab = .history
            router.historySegment = .statistics
            router.historyPath = []
        case .account(let id):
            router.selectedTab = .accounts
            router.accountsPath = [.account(id)]
        case .instruments:
            router.selectedTab = .accounts
            router.accountsPath = [.instruments]
        }
    }

    // MARK: Contenuto

    @ViewBuilder
    private var detail: some View {
        switch section {
        case .summary:
            NavigationStack(path: $router.homePath) {
                HomeView(
                    operations: database.operations,
                    transfers: database.transfers,
                    movements: database.movements,
                    accounts: database.accounts,
                    assets: database.assets
                )
                .toolbar { NewItemToolbarItem() }
            }
        case .movements:
            HistoryView(
                operations: database.operations,
                transfers: database.transfers,
                movements: database.movements,
                categories: database.categories,
                accounts: database.accounts,
                assets: database.assets
            )
        case .statistics:
            MacStatisticsView(
                operations: database.operations,
                transfers: database.transfers,
                movements: database.movements,
                categories: database.categories,
                accounts: database.accounts,
                assets: database.assets
            )
            .toolbar { NewItemToolbarItem() }
        case .account, .instruments:
            MacAccountsView(
                operations: database.operations,
                transfers: database.transfers,
                movements: database.movements,
                assets: database.assets,
                instruments: database.instruments
            )
        case nil:
            ContentUnavailableView("Seleziona una voce", systemImage: "sidebar.left")
        }
    }
}
#endif
