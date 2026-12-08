import Core
import DesignSystem
import SwiftUI

/// I filtri a pillola e i movimenti di un conto raggruppati per mese (MIGLIORIE-GRAFICHE C1). Le stesse sezioni
/// nel dettaglio del conto e in "Mostra tutti"; i dettagli si aprono nello stack di Conti. I trasferimenti hanno
/// titolo e segno visti dal conto: "Verso Risparmi −200,00 €".
struct AccountMovementSections: View {
    @Bindable var model: AccountMovementsModel
    @Binding var pendingDeletion: MovementID?
    let deleter: MovementDeleter
    @Binding var deleteError: String?
    @Environment(AppRouter.self) private var router

    var body: some View {
        Section {
            FilterPills(
                [
                    (AccountMovementsModel.Filter.all, "Tutti"),
                    (.income, "Entrate"),
                    (.expense, "Uscite"),
                    (.transfers, "Trasferimenti"),
                ],
                selection: $model.filter
            )
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        } header: {
            Text("Movimenti")
        }
        if model.hasLoaded, model.items.isEmpty {
            Section {
                Text(emptyText)
                    .foregroundStyle(.secondary)
            }
        }
        ForEach(model.sections) { section in
            Section(DayFormat.monthTitle(section.key)) {
                ForEach(section.items) { item in
                    AccountsRouteRow(route: AccountsRoute(item.id), isSelectable: false) {
                        MovementRow(item: item, today: today, account: model.accountID, titleRelativeToAccount: true)
                    }
                    .movementActions(item.id, pendingDeletion: $pendingDeletion) {
                        deleteMovement(item.id, deleter: deleter, router: router) { deleteError = $0 }
                    }
                }
            }
        }
    }

    private var emptyText: LocalizedStringKey {
        switch model.filter {
        case .all: "Nessun movimento su questo conto."
        case .income: "Nessuna entrata su questo conto."
        case .expense: "Nessuna uscita su questo conto."
        case .transfers: "Nessun trasferimento su questo conto."
        }
    }

    private var today: Day {
        Day(containing: Date())
    }
}

/// "Mostra tutti" dal dettaglio di un conto (MIGLIORIE-GRAFICHE C1): tutti i movimenti del conto, a pagine,
/// nello stesso stack di Conti. "Indietro" riporta al conto.
struct AccountMovementsView: View {
    @State private var model: AccountMovementsModel
    @State private var pendingDeletion: MovementID?
    @State private var deleteError: String?
    private let deleter: MovementDeleter

    init(accountID: AccountID, kind: MovementKind?, repositories: AccountsRepositories) {
        deleter = repositories.deleter
        _model = State(initialValue: AccountMovementsModel(
            accountID: accountID, filter: AccountMovementsModel.Filter(kind), movements: repositories.movements
        ))
    }

    var body: some View {
        List {
            AccountMovementSections(
                model: model,
                pendingDeletion: $pendingDeletion,
                deleter: deleter,
                deleteError: $deleteError
            )
            if model.hasMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .onAppear { model.loadMore() }
            }
        }
        .appListStyle()
        .overlay {
            if model.loadFailed, model.items.isEmpty {
                ContentUnavailableView(
                    "Dati non disponibili",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Non è stato possibile caricare i movimenti.")
                )
            }
        }
        .navigationTitle("Movimenti")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .movementDeletionAlert($deleteError)
        .task(id: model.query) { await model.observe() }
    }
}
