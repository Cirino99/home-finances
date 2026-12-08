import Core
import DesignSystem
import OperationEditorFeature
import SwiftUI

/// Storico (§ 8.3). `router.historyPath` è l'unica fonte del percorso: su iPhone è lo stack
/// (§ 7.3), su iPad e Mac il primo elemento è la selezione e il resto lo stack del dettaglio.
public struct HistoryView: View {
    private let repositories: HistoryRepositories
    @Environment(AppRouter.self) private var router

    public init(
        operations: any OperationRepository,
        transfers: any TransferRepository,
        movements: any MovementRepository,
        categories: any CategoryRepository,
        accounts: any AccountRepository,
        assets: any AssetRepository
    ) {
        repositories = HistoryRepositories(
            operations: operations,
            transfers: transfers,
            movements: movements,
            categories: categories,
            accounts: accounts,
            assets: assets
        )
    }

    public var body: some View {
        @Bindable var router = router
        #if os(macOS)
        // Sul Mac un solo stack: Operazioni è la tabella con l'inspector, Mesi e Anni le viste di sempre, che
        // aprono il periodo sopra di sé (MIGLIORIE-GRAFICHE M2).
        NavigationStack(path: $router.historyPath) {
            MacHistoryRoot(repositories: repositories)
                .navigationDestination(for: HistoryRoute.self) { route in
                    HistoryDestination(route: route, repositories: repositories)
                }
        }
        #else
        SplitNavigation(
            path: $router.historyPath,
            placeholder: "Seleziona un elemento",
            placeholderSymbol: "list.bullet.rectangle"
        ) { selection in
            HistoryRoot(repositories: repositories, selection: selection)
        } destination: { route in
            HistoryDestination(route: route, repositories: repositories)
        }
        #endif
    }
}

#if os(macOS)
/// I segmenti del Mac nella toolbar: Operazioni (la tabella), Mesi e Anni. Le Statistiche sono una voce della
/// sidebar (M1).
private struct MacHistoryRoot: View {
    let repositories: HistoryRepositories
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        Group {
            switch router.historySegment {
            case .months:
                MonthsListView(year: nil, repositories: repositories, selection: nil)
                    .navigationTitle("Mesi")
            case .years:
                YearsListView(repositories: repositories, selection: nil)
                    .navigationTitle("Anni")
            case .operations, .statistics:
                MacMovementsView(repositories: repositories)
            }
        }
        .toolbar {
            NewItemToolbarItem()
            ToolbarItem(placement: .principal) {
                Picker("Vista", selection: $router.historySegment) {
                    Text("Operazioni").tag(HistorySegment.operations)
                    Text("Mesi").tag(HistorySegment.months)
                    Text("Anni").tag(HistorySegment.years)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
    }
}
#endif

/// Ciò che apre una route dello Storico: un movimento, un mese, un anno, le Statistiche o i movimenti di una
/// categoria. La stessa nello Storico e nelle Statistiche del Mac (MIGLIORIE-GRAFICHE M1).
struct HistoryDestination: View {
    let route: HistoryRoute
    let repositories: HistoryRepositories
    @Environment(AppRouter.self) private var router

    var body: some View {
        switch route {
        case .operation(let id):
            OperationDetailView(id: id, operations: repositories.operations) {
                router.historyPath.removeAll { $0 == route }
            }
        case .transfer(let id):
            TransferDetailView(id: id, transfers: repositories.transfers) {
                router.historyPath.removeAll { $0 == route }
            }
        case .assetTrade(let id):
            AssetTradeDetailView(id: id, assets: repositories.assets) {
                router.historyPath.removeAll { $0 == route }
            }
        case .assetTransfer(let id):
            AssetTransferDetailView(id: id, assets: repositories.assets) {
                router.historyPath.removeAll { $0 == route }
            }
        case .month(let month):
            OperationListView(month: month, repositories: repositories)
                .navigationTitle(DayFormat.monthTitle(month))
                .toolbar { StatisticsButton(period: .month(month)) }
        case .year(let year):
            MonthsListView(year: year, repositories: repositories)
                .navigationTitle(String(year))
                .toolbar { StatisticsButton(period: .year(year)) }
        case .statistics(let period):
            // Il titolo sta qui: come vista dello Storico le Statistiche stanno sotto "Storico" (S1).
            StatisticsView(period: period, repositories: repositories, isHistoryRoot: false)
                .navigationTitle("Statistiche")
        case .category(let id, let period):
            OperationListView(category: id, period: period, repositories: repositories)
        }
    }
}

#if os(macOS)
/// Le Statistiche come voce della sidebar del Mac (MIGLIORIE-GRAFICHE M1, M6): una categoria apre i suoi movimenti
/// nello stesso stack, e "Indietro" riporta alle Statistiche.
public struct MacStatisticsView: View {
    private let repositories: HistoryRepositories
    @Environment(AppRouter.self) private var router

    public init(
        operations: any OperationRepository,
        transfers: any TransferRepository,
        movements: any MovementRepository,
        categories: any CategoryRepository,
        accounts: any AccountRepository,
        assets: any AssetRepository
    ) {
        repositories = HistoryRepositories(
            operations: operations,
            transfers: transfers,
            movements: movements,
            categories: categories,
            accounts: accounts,
            assets: assets
        )
    }

    public var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.historyPath) {
            StatisticsView(period: .month(YearMonth(containing: Date())), repositories: repositories, isHistoryRoot: true)
                .navigationTitle("Statistiche")
                .navigationDestination(for: HistoryRoute.self) { route in
                    HistoryDestination(route: route, repositories: repositories)
                }
        }
    }
}
#endif

/// Apre le Statistiche di un mese o di un anno (§ 8.10): si aggiungono al percorso, e "indietro" riporta lì.
/// Le Statistiche del periodo corrente sono la quarta vista dello Storico (MIGLIORIE-GRAFICHE S1).
private struct StatisticsButton: ToolbarContent {
    let period: StatisticsPeriod
    @Environment(AppRouter.self) private var router

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Statistiche", systemImage: "chart.pie") {
                router.historyPath.append(.statistics(period))
            }
        }
    }
}

/// Picker a segmenti ed elenco del segmento scelto.
private struct HistoryRoot: View {
    let repositories: HistoryRepositories
    let selection: Binding<HistoryRoute?>?
    @Environment(AppRouter.self) private var router
    #if os(iOS)
    // La ricerca sta nella stessa barra del selettore: qui il testo e il focus, l'elenco li usa.
    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool
    #endif

    var body: some View {
        @Bindable var router = router
        Group {
            switch router.historySegment {
            case .operations:
                #if os(iOS)
                OperationListView(month: nil, repositories: repositories, selection: selection, searchText: $searchText)
                #else
                OperationListView(month: nil, repositories: repositories, selection: selection)
                #endif
            case .months:
                MonthsListView(year: nil, repositories: repositories, selection: selection)
            case .years:
                YearsListView(repositories: repositories, selection: selection)
            case .statistics:
                StatisticsView(period: .month(YearMonth(containing: Date())), repositories: repositories, isHistoryRoot: true)
            }
        }
        #if os(iOS)
        // Barra di sistema: il contenuto che scorre sotto viene sfocato, invece di leggersi attraverso i controlli.
        // Una sola barra per selettore e ricerca: con due barre impilate, ognuna con il proprio bordo sfocato,
        // il passaggio tra titolo grande e piccolo scattava scorrendo lentamente verso la cima.
        .safeAreaBar(edge: .top) {
            VStack(spacing: 0) {
                segmentPicker($router.historySegment)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                if router.historySegment == .operations {
                    HistorySearchField(text: $searchText, isFocused: $isSearchFocused)
                }
            }
        }
        .onAppear(perform: focusSearchIfPending)
        .onChange(of: router.isSearchPending) { focusSearchIfPending() }
        #else
        .safeAreaInset(edge: .top) {
            segmentPicker($router.historySegment)
                .padding(.horizontal)
                .padding(.bottom, 8)
        }
        #endif
        .navigationTitle("Storico")
        #if os(iOS)
        // Titolo grande ma fisso nella barra: con il titolo che si comprime, il rimbalzo in cima faceva
        // alternare titolo grande e piccolo, perché ogni cambio spostava il selettore e la ricerca sotto.
        .toolbarTitleDisplayMode(.inlineLarge)
        #endif
        .toolbar {
            // Azione, non sezione: sta nella toolbar, o nell'accessorio della tab bar su iPhone (§ 7.2, G1).
            NewItemToolbarItem()
        }
    }

    #if os(iOS)
    /// ⌘F con una tastiera esterna (§ 7.4): il router porta già sul segmento Operazioni.
    private func focusSearchIfPending() {
        guard router.isSearchPending, router.historySegment == .operations else { return }
        router.isSearchPending = false
        isSearchFocused = true
    }
    #endif

    private func segmentPicker(_ selection: Binding<HistorySegment>) -> some View {
        Picker("Vista", selection: selection) {
            Text("Operazioni").tag(HistorySegment.operations)
            Text("Mesi").tag(HistorySegment.months)
            Text("Anni").tag(HistorySegment.years)
            #if os(iOS)
            // Sul Mac le Statistiche sono una voce della sidebar (MIGLIORIE-GRAFICHE M1, M6).
            Text("Statistiche").tag(HistorySegment.statistics)
            #endif
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}
