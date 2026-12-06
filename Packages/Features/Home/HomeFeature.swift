import Core
import DesignSystem
import OperationEditorFeature
import SwiftUI

/// Home (§ 8.2): riepilogo del mese, aggiunta rapida e ultime operazioni.
public struct HomeView: View {
    private let operations: any OperationRepository
    private let transfers: any TransferRepository
    private let assets: any AssetRepository
    @State private var model: HomeModel
    @State private var pendingDeletion: MovementID?
    @State private var deleteError: String?
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    public init(
        operations: any OperationRepository,
        transfers: any TransferRepository,
        movements: any MovementRepository,
        accounts: any AccountRepository,
        assets: any AssetRepository
    ) {
        self.operations = operations
        self.transfers = transfers
        self.assets = assets
        _model = State(initialValue: HomeModel(operations: operations, movements: movements, accounts: accounts))
    }

    public var body: some View {
        List {
            Section {
                monthSelector
                if let currency = model.currency {
                    PeriodSummary(totals: model.totals, currency: currency)
                        .listRowSeparator(.hidden, edges: .top)
                }
            }
            Section {
                quickAdd
            }
            recentSection
        }
        .appListStyle()
        #if os(iOS)
        .listSectionSpacing(.compact)
        #endif
        .navigationTitle("Home")
        #if os(iOS)
        // Come lo Storico: titolo grande ma fisso nella barra, uguale in tutte le sezioni (§ 9).
        .toolbarTitleDisplayMode(.inlineLarge)
        #endif
        .navigationDestination(for: HomeRoute.self) { route in
            switch route {
            case .operation(let id):
                OperationDetailView(id: id, operations: operations)
            case .transfer(let id):
                TransferDetailView(id: id, transfers: transfers)
            case .assetTrade(let id):
                AssetTradeDetailView(id: id, assets: assets)
            case .assetTransfer(let id):
                AssetTransferDetailView(id: id, assets: assets)
            }
        }
        .movementDeletionAlert($deleteError)
        .task(id: model.month) { await model.observeTotals() }
        .task { await model.observeRecent() }
        .task { await model.observeCurrency() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.refreshToday()
            }
        }
    }

    /// Come nello Storico (PIANO-GRAFICA § 2.5). Un dettaglio aperto su questo movimento non avrebbe più nulla da mostrare.
    private func delete(_ id: MovementID) {
        let route = HomeRoute(id)
        router.homePath.removeAll { $0 == route }
        let deleter = MovementDeleter(operations: operations, transfers: transfers, assets: assets)
        Task {
            do {
                try await deleter.delete(id)
            } catch {
                deleteError = MovementDeleter.failureMessage(for: error, of: id)
            }
        }
    }

    private var monthSelector: some View {
        HStack {
            monthArrow("Mese precedente", systemImage: "chevron.left", action: model.goToPreviousMonth)
                .disabled(!model.canGoToPreviousMonth)
            Spacer()
            Button(action: model.goToCurrentMonth) {
                Text(DayFormat.monthTitle(model.month))
                    .font(.headline)
                    .foregroundStyle(Color.primary)
            }
            .accessibilityHint(model.isCurrentMonth ? "" : "Torna al mese corrente")
            Spacer()
            monthArrow("Mese successivo", systemImage: "chevron.right", action: model.goToNextMonth)
                .disabled(!model.canGoToNextMonth)
        }
        .buttonStyle(.borderless)
        .listRowSeparator(.hidden)
    }

    /// Area toccabile di 44 punti, come chiedono le HIG, anche se l'icona è piccola.
    private func monthArrow(
        _ title: LocalizedStringKey,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }

    private var quickAdd: some View {
        ActionButtonRow {
            ActionButton("Entrata", systemImage: "plus", iconColor: OperationKind.income.color) {
                router.newOperation(kind: .income)
            }
            ActionButton("Uscita", systemImage: "plus", iconColor: OperationKind.expense.color) {
                router.newOperation(kind: .expense)
            }
        }
    }

    @ViewBuilder
    private var recentSection: some View {
        if model.hasLoadedRecent {
            if model.recent.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("Nessuna operazione", systemImage: "tray")
                    } actions: {
                        Button("Aggiungi la prima") { router.newOperation() }
                    }
                }
            } else {
                Section("Ultime operazioni") {
                    ForEach(model.recent) { item in
                        NavigationLink(value: HomeRoute(item.id)) {
                            MovementRow(item: item, today: model.today)
                        }
                        .movementActions(item.id, pendingDeletion: $pendingDeletion) { delete(item.id) }
                    }
                    Button {
                        router.showAllOperations()
                    } label: {
                        Text("Vedi tutte")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                }
            }
        } else if model.loadFailed {
            Section {
                Text("Non è stato possibile caricare i dati.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
