import Core
import DesignSystem
import OperationEditorFeature
import SwiftUI

public extension View {
    /// Esegue le `AccountAction` chieste fuori da Gestisci conti (MIGLIORIE-GRAFICHE M5): lo stesso editor del conto
    /// e la stessa rimozione, con lo stesso avviso, "Trasferisci" e l'archiviazione automatica (`AccountRemoval`).
    func accountActions(
        _ action: Binding<AccountAction?>,
        repository: any AccountRepository,
        transfers: any TransferRepository,
        movements: any MovementRepository
    ) -> some View {
        modifier(AccountActionsPresenter(
            action: action, repository: repository, transfers: transfers, movements: movements
        ))
    }
}

private struct AccountActionsPresenter: ViewModifier {
    private struct TransferSource: Identifiable {
        let id: AccountID
    }

    @Binding var action: AccountAction?
    let repository: any AccountRepository
    let transfers: any TransferRepository
    let movements: any MovementRepository
    @State private var editing: Account?
    @State private var removal: AccountRemoval?
    @State private var accounts: [Account] = []
    @State private var transferSource: TransferSource?
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: action) { _, newValue in
                guard let newValue else { return }
                action = nil
                handle(newValue)
            }
            .sheet(item: $editing) { account in
                AccountEditor(account: account) { values in
                    try await repository.update(
                        account.id, name: values.name, initialBalance: values.initialBalance,
                        kind: values.kind, color: values.color
                    )
                }
                .inheritedPrivacyCover()
            }
            .confirmationDialog(
                removal?.title ?? "Il conto ha ancora un saldo",
                isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                titleVisibility: .visible,
                presenting: removal
            ) { removal in
                if removal.balance != 0, canTransfer(from: removal.account) {
                    Button("Trasferisci") { transferSource = TransferSource(id: removal.account.id) }
                }
                Button("Rimuovi comunque", role: .destructive) {
                    perform { _ = try await repository.remove(removal.account.id) }
                }
            } message: { removal in
                Text(removal.message)
            }
            .sheet(item: $transferSource) { source in
                TransferEditorView(
                    model: TransferEditorModel(from: source.id, transfers: transfers, movements: movements),
                    onSaved: {}
                )
                .inheritedPrivacyCover()
            }
            .alert(
                "Attenzione",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
                presenting: errorMessage
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { text in
                Text(text)
            }
    }

    private func handle(_ action: AccountAction) {
        perform {
            accounts = try await repository.observeAccounts(includingArchived: true).currentValue()
            switch action {
            case .edit(let id):
                editing = accounts.first { $0.id == id }
            case .remove(let id):
                guard let account = accounts.first(where: { $0.id == id }) else { return }
                if let pending = try await AccountRemoval.check(account, movements: movements) {
                    removal = pending
                } else {
                    _ = try await repository.remove(id)
                }
            }
        }
    }

    /// Serve un altro conto attivo su cui spostare il saldo.
    private func canTransfer(from account: Account) -> Bool {
        !account.isArchived && accounts.contains { !$0.isArchived && $0.id != account.id }
    }

    private func perform(_ work: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await work()
            } catch {
                errorMessage = AccountRemoval.failureMessage(for: error)
            }
        }
    }
}
