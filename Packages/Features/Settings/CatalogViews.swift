import Core
import DesignSystem
import OperationEditorFeature
import SwiftUI

/// Gestione delle categorie (§ 8.6): divise per tipo, con aggiunta, modifica, ordine e archiviazione.
struct CategoriesView: View {
    private struct NewCategory: Identifiable {
        let kind: OperationKind
        var id: OperationKind { kind }
    }

    let repository: any CategoryRepository
    @State private var categories: [OperationCategory] = []
    @State private var editing: OperationCategory?
    @State private var creating: NewCategory?
    @State private var errorMessage: String?
    #if os(macOS)
    @State private var selection: CategoryID?
    #endif

    var body: some View {
        content
        .navigationTitle("Categorie")
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                EditButton()
            }
        }
        #endif
        .sheet(item: $editing) { category in
            CategoryEditor(name: category.name, symbol: category.symbol, color: category.color, isNew: false) { name, symbol, color in
                try await repository.update(category.id, name: name, symbol: symbol, color: color)
            }
            .inheritedPrivacyCover()
        }
        .sheet(item: $creating) { new in
            CategoryEditor(name: "", symbol: "tag", color: .blue, isNew: true) { name, symbol, color in
                try await repository.create(name: name, kind: new.kind, symbol: symbol, color: color)
            }
            .inheritedPrivacyCover()
        }
        .catalogErrorAlert($errorMessage)
        .task {
            do {
                for try await value in repository.observeCategories(includingArchived: true) {
                    categories = value
                }
            } catch {
                errorMessage = "Non è stato possibile caricare le categorie."
            }
        }
    }

    private var archived: [OperationCategory] {
        categories.filter(\.isArchived)
    }

    #if os(macOS)
    /// Su Mac, come le Impostazioni di sistema (MIGLIORIE-GRAFICHE M3): elenco con selezione, + e − sotto,
    /// doppio clic per modificare in un foglio. Il + chiede il tipo, che non si cambia dopo (§ 6.2).
    private var content: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                macSection("Uscite", kind: .expense)
                macSection("Entrate", kind: .income)
                if !archived.isEmpty {
                    Section("Archiviate") {
                        ForEach(archived) { category in
                            row(category).tag(category.id)
                        }
                    }
                }
            }
            .listStyle(.bordered)
            .contextMenu(forSelectionType: CategoryID.self) { ids in
                if let category = category(ids) {
                    if category.isArchived {
                        Button("Ripristina") { restore(category) }
                    } else {
                        Button("Modifica…") { editing = category }
                        Button("Rimuovi", role: .destructive) { remove(category) }
                    }
                }
            } primaryAction: { ids in
                if let category = category(ids), !category.isArchived {
                    editing = category
                }
            }
            AddRemoveBar(
                removeTitle: "Rimuovi la categoria",
                isRemoveDisabled: selectedActiveCategory == nil,
                onRemove: { if let category = selectedActiveCategory { remove(category) } }
            ) {
                Menu {
                    Button("Categoria di uscita") { creating = NewCategory(kind: .expense) }
                    Button("Categoria di entrata") { creating = NewCategory(kind: .income) }
                } label: {
                    Image(systemName: "plus")
                }
                .menuIndicator(.hidden)
                .accessibilityLabel("Aggiungi una categoria")
            }
        }
    }

    private func macSection(_ title: LocalizedStringKey, kind: OperationKind) -> some View {
        let items = categories.filter { $0.kind == kind && !$0.isArchived }
        return Section(title) {
            ForEach(items) { category in
                row(category).tag(category.id)
            }
            .onMove { source, destination in
                var ids = items.map(\.id)
                ids.move(fromOffsets: source, toOffset: destination)
                perform { try await repository.reorder(ids) }
            }
        }
    }

    private func category(_ ids: Set<CategoryID>) -> OperationCategory? {
        guard let id = ids.first else { return nil }
        return categories.first { $0.id == id }
    }

    private var selectedActiveCategory: OperationCategory? {
        categories.first { $0.id == selection && !$0.isArchived }
    }
    #else
    private var content: some View {
        List {
            section("Uscite", kind: .expense)
            section("Entrate", kind: .income)
            if !archived.isEmpty {
                Section("Archiviate") {
                    ForEach(archived) { category in
                        row(category)
                            .swipeActions {
                                Button("Ripristina") { restore(category) }
                            }
                            .contextMenu {
                                Button("Ripristina") { restore(category) }
                            }
                    }
                }
            }
        }
        .appListStyle()
    }
    #endif

    private func restore(_ category: OperationCategory) {
        perform { try await repository.setArchived(category.id, isArchived: false) }
    }

    private func section(_ title: LocalizedStringKey, kind: OperationKind) -> some View {
        let items = categories.filter { $0.kind == kind && !$0.isArchived }
        return Section(title) {
            ForEach(items) { category in
                Button {
                    editing = category
                } label: {
                    row(category)
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button("Rimuovi", role: .destructive) { remove(category) }
                }
                .contextMenu {
                    Button("Modifica") { editing = category }
                    Button("Rimuovi", role: .destructive) { remove(category) }
                }
            }
            .onMove { source, destination in
                var ids = items.map(\.id)
                ids.move(fromOffsets: source, toOffset: destination)
                perform { try await repository.reorder(ids) }
            }
            Button("Aggiungi", systemImage: "plus") { creating = NewCategory(kind: kind) }
        }
    }

    private func row(_ category: OperationCategory) -> some View {
        HStack(spacing: 12) {
            CategoryIcon(symbol: category.symbol, color: category.color)
            Text(category.name)
            Spacer()
        }
        .contentShape(Rectangle())
    }

    /// Con operazioni collegate la categoria viene archiviata e passa nella sezione apposita.
    private func remove(_ category: OperationCategory) {
        perform { _ = try await repository.remove(category.id) }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                errorMessage = "Operazione non riuscita."
            }
        }
    }
}

/// Gestione dei conti (§ 8.6). Pubblica: la apre anche il tab Conti, con "Gestisci conti" (§ 8.7).
public struct AccountsCatalogView: View {
    private enum Editing: Identifiable {
        case new
        case existing(Account)

        var id: String {
            switch self {
            case .new: "new"
            case .existing(let account): account.id.rawValue.uuidString
            }
        }
    }

    /// Trasferimento proposto prima di rimuovere un conto con un saldo.
    private struct TransferSource: Identifiable {
        let id: AccountID
    }

    private let repository: any AccountRepository
    private let transfers: any TransferRepository
    private let movements: any MovementRepository
    private let currency: String?
    @State private var accounts: [Account] = []
    @State private var balances: [AccountID: Int64] = [:]
    @State private var editing: Editing?
    @State private var pendingRemoval: AccountRemoval?
    @State private var transferSource: TransferSource?
    @State private var errorMessage: String?
    #if os(macOS)
    @State private var selection: AccountID?
    #endif

    /// `currency` è la valuta dei conti nuovi; senza, quella dei conti esistenti (una sola in v1, § 6.1).
    public init(
        repository: any AccountRepository,
        transfers: any TransferRepository,
        movements: any MovementRepository,
        currency: String? = nil
    ) {
        self.repository = repository
        self.transfers = transfers
        self.movements = movements
        self.currency = currency
    }

    private var newAccountCurrency: String {
        currency ?? accounts.first?.currency ?? "EUR"
    }

    public var body: some View {
        content
        .navigationTitle("Conti")
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                EditButton()
            }
        }
        #endif
        .sheet(item: $editing) { editing in
            Group {
                switch editing {
                case .new:
                    AccountEditor(newIn: newAccountCurrency) { values in
                        try await repository.create(
                            name: values.name, currency: newAccountCurrency, initialBalance: values.initialBalance,
                            kind: values.kind, color: values.color
                        )
                    }
                case .existing(let account):
                    AccountEditor(account: account) { values in
                        try await repository.update(
                            account.id, name: values.name, initialBalance: values.initialBalance,
                            kind: values.kind, color: values.color
                        )
                    }
                }
            }
            .inheritedPrivacyCover()
        }
        // Sopra questa schermata, che sia nelle Impostazioni o nel tab Conti: su Mac le Impostazioni
        // sono una finestra a parte, e l'editor della finestra principale non si vedrebbe.
        .sheet(item: $transferSource) { source in
            TransferEditorView(
                model: TransferEditorModel(from: source.id, transfers: transfers, movements: movements),
                onSaved: {}
            )
            .inheritedPrivacyCover()
        }
        .catalogErrorAlert($errorMessage)
        .task {
            do {
                for try await value in repository.observeAccounts(includingArchived: true) {
                    accounts = value
                }
            } catch {
                errorMessage = "Non è stato possibile caricare i conti."
            }
        }
        .task {
            do {
                for try await value in movements.observeBalances() {
                    balances = Dictionary(uniqueKeysWithValues: value.map { ($0.account.id, $0.balance) })
                }
            } catch {
                errorMessage = "Non è stato possibile caricare i saldi dei conti."
            }
        }
    }

    private var activeAccounts: [Account] {
        accounts.filter { !$0.isArchived }
    }

    private var archivedAccounts: [Account] {
        accounts.filter(\.isArchived)
    }

    private func restore(_ account: Account) {
        perform { try await repository.setArchived(account.id, isArchived: false) }
    }

    #if os(macOS)
    /// Su Mac, come le Impostazioni di sistema (MIGLIORIE-GRAFICHE M3): elenco con selezione, + e − sotto,
    /// doppio clic per modificare in un foglio. Gli archiviati restano in fondo.
    private var content: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                Section {
                    ForEach(activeAccounts) { account in
                        row(account).tag(account.id)
                    }
                    .onMove { source, destination in
                        var ids = activeAccounts.map(\.id)
                        ids.move(fromOffsets: source, toOffset: destination)
                        perform { try await repository.reorder(ids) }
                    }
                }
                if !archivedAccounts.isEmpty {
                    Section("Archiviati") {
                        ForEach(archivedAccounts) { account in
                            row(account).tag(account.id)
                        }
                    }
                }
            }
            .listStyle(.bordered)
            .contextMenu(forSelectionType: AccountID.self) { ids in
                if let account = account(ids) {
                    if account.isArchived {
                        Button("Ripristina") { restore(account) }
                    } else {
                        Button("Modifica…") { editing = .existing(account) }
                        Button("Rimuovi conto…", role: .destructive) { remove(account) }
                    }
                }
            } primaryAction: { ids in
                if let account = account(ids), !account.isArchived {
                    editing = .existing(account)
                }
            }
            AddRemoveBar(
                removeTitle: "Rimuovi conto…",
                isRemoveDisabled: selectedActiveAccount == nil,
                onRemove: { if let account = selectedActiveAccount { remove(account) } }
            ) {
                Button {
                    editing = .new
                } label: {
                    Image(systemName: "plus")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Aggiungi un conto")
            }
        }
        // Sull'elenco: sul Mac la conferma è un foglio della finestra, non un popover sulla riga.
        .confirmationDialog(
            pendingRemoval?.title ?? "Il conto ha ancora un saldo",
            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
            titleVisibility: .visible,
            presenting: pendingRemoval
        ) { removal in
            removalActions(removal)
        } message: { removal in
            Text(removal.message)
        }
    }

    private func account(_ ids: Set<AccountID>) -> Account? {
        guard let id = ids.first else { return nil }
        return accounts.first { $0.id == id }
    }

    private var selectedActiveAccount: Account? {
        accounts.first { $0.id == selection && !$0.isArchived }
    }
    #else
    private var content: some View {
        List {
            let active = activeAccounts
            Section {
                ForEach(active) { account in
                    Button {
                        editing = .existing(account)
                    } label: {
                        row(account)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Rimuovi", role: .destructive) { remove(account) }
                    }
                    .contextMenu {
                        Button("Modifica") { editing = .existing(account) }
                        Button("Rimuovi", role: .destructive) { remove(account) }
                    }
                    // Sulla riga e non sull'elenco: su iOS 26 la conferma è un popover che punta a chi la apre.
                    .confirmationDialog(
                        pendingRemoval?.title ?? "Il conto ha ancora un saldo",
                        isPresented: isConfirmingRemoval(of: account),
                        titleVisibility: .visible,
                        presenting: pendingRemoval
                    ) { removal in
                        removalActions(removal)
                    } message: { removal in
                        Text(removal.message)
                    }
                }
                .onMove { source, destination in
                    var ids = active.map(\.id)
                    ids.move(fromOffsets: source, toOffset: destination)
                    perform { try await repository.reorder(ids) }
                }
                Button("Aggiungi", systemImage: "plus") { editing = .new }
            }
            if !archivedAccounts.isEmpty {
                Section("Archiviati") {
                    ForEach(archivedAccounts) { account in
                        row(account)
                            .swipeActions {
                                Button("Ripristina") { restore(account) }
                            }
                            .contextMenu {
                                Button("Ripristina") { restore(account) }
                            }
                    }
                }
            }
        }
        .appListStyle()
    }
    #endif

    /// Le scelte prima di rimuovere un conto con un saldo o con asset: trasferire la liquidità o rimuoverlo comunque.
    @ViewBuilder
    private func removalActions(_ removal: AccountRemoval) -> some View {
        if removal.balance != 0, canTransfer(from: removal.account) {
            Button("Trasferisci") { transferSource = TransferSource(id: removal.account.id) }
        }
        Button("Rimuovi comunque", role: .destructive) {
            perform { _ = try await repository.remove(removal.account.id) }
        }
    }

    private func isConfirmingRemoval(of account: Account) -> Binding<Bool> {
        Binding(
            get: { pendingRemoval?.id == account.id },
            set: { isPresented in
                if !isPresented, pendingRemoval?.id == account.id {
                    pendingRemoval = nil
                }
            }
        )
    }

    /// Serve un altro conto attivo su cui spostare il saldo.
    private func canTransfer(from account: Account) -> Bool {
        !account.isArchived && accounts.contains { !$0.isArchived && $0.id != account.id }
    }

    /// Saldo attuale, come nel tab Conti (§ 8.7). Il saldo iniziale si vede aprendo il conto.
    private func row(_ account: Account) -> some View {
        HStack(spacing: 12) {
            AccountIcon(account)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name)
                Text(account.kind.title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let balance = balances[account.id] {
                Text(MoneyFormat.string(minorUnits: balance, currency: account.currency, signed: true))
                    .monospacedDigit()
                    .foregroundStyle(balance < 0 ? Color.expense : Color.primary)
                    .accessibilityLabel("Saldo attuale: \(MoneyFormat.string(minorUnits: balance, currency: account.currency))")
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Con un saldo diverso da zero o con asset posseduti si avvisa prima (`AccountRemoval`).
    private func remove(_ account: Account) {
        perform {
            if let removal = try await AccountRemoval.check(account, movements: movements) {
                pendingRemoval = removal
            } else {
                _ = try await repository.remove(account.id)
            }
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                errorMessage = AccountRemoval.failureMessage(for: error)
            }
        }
    }
}

private extension View {
    func catalogErrorAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Attenzione",
            isPresented: Binding(get: { message.wrappedValue != nil }, set: { _ in message.wrappedValue = nil }),
            presenting: message.wrappedValue
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { text in
            Text(text)
        }
    }
}

private extension CategoryColor {
    /// Per VoiceOver.
    var spokenName: LocalizedStringKey {
        switch self {
        case .gray: "Grigio"
        case .red: "Rosso"
        case .orange: "Arancione"
        case .yellow: "Giallo"
        case .green: "Verde"
        case .mint: "Menta"
        case .teal: "Verde acqua"
        case .blue: "Blu"
        case .indigo: "Indaco"
        case .purple: "Viola"
        case .pink: "Rosa"
        case .brown: "Marrone"
        }
    }
}

// MARK: Editor

/// I colori tra cui scegliere, per categorie e conti.
private struct ColorGrid: View {
    @Binding var selection: CategoryColor

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40))], spacing: 12) {
            ForEach(CategoryColor.allCases, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    Circle()
                        .fill(option.color)
                        .frame(width: 32, height: 32)
                        .overlay {
                            if selection == option {
                                Image(systemName: "checkmark")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.spokenName)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

private struct CategoryEditor: View {
    /// SF Symbol tra cui scegliere.
    private static let symbols = [
        "tag", "house", "cart", "car", "tram", "airplane", "fuelpump", "fork.knife", "cup.and.saucer",
        "cross.case", "pills", "heart", "gamecontroller", "film", "music.note", "book", "graduationcap",
        "tshirt", "gift", "pawprint", "leaf", "bolt", "drop", "phone", "wifi", "repeat", "wrench.and.screwdriver",
        "banknote", "creditcard", "briefcase", "building.columns", "arrow.uturn.backward.circle", "ellipsis.circle",
    ]

    @State private var name: String
    @State private var symbol: String
    @State private var color: CategoryColor
    private let initial: (name: String, symbol: String, color: CategoryColor)
    private let isNew: Bool
    private let onSave: @MainActor (String, String, CategoryColor) async throws -> Void
    @State private var saveError: String?
    @Environment(\.dismiss) private var dismiss

    init(
        name: String,
        symbol: String,
        color: CategoryColor,
        isNew: Bool,
        onSave: @escaping @MainActor (String, String, CategoryColor) async throws -> Void
    ) {
        _name = State(initialValue: name)
        _symbol = State(initialValue: symbol)
        _color = State(initialValue: color)
        initial = (name, symbol, color)
        self.isNew = isNew
        self.onSave = onSave
    }

    var body: some View {
        EditorForm(
            title: isNew ? "Nuova categoria" : "Modifica categoria",
            canSave: !trimmedName.isEmpty,
            hasChanges: name != initial.name || symbol != initial.symbol || color != initial.color,
            saveError: saveError,
            onSave: save
        ) {
            Section {
                HStack(spacing: 12) {
                    CategoryIcon(symbol: symbol, color: color)
                    TextField("Nome", text: $name)
                }
            }
            Section("Colore") {
                ColorGrid(selection: $color)
            }
            Section("Icona") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 12) {
                    ForEach(Array(Self.symbols.enumerated()), id: \.element) { index, option in
                        Button {
                            symbol = option
                        } label: {
                            Image(systemName: option)
                                .font(.title3)
                                .frame(width: 40, height: 40)
                                .background(
                                    symbol == option ? color.color.opacity(0.25) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: DesignMetrics.cornerRadius)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Icona \(index + 1)")
                        .accessibilityAddTraits(symbol == option ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        Task {
            do {
                try await onSave(trimmedName, symbol, color)
                dismiss()
            } catch RepositoryError.nameInUse {
                saveError = String(localized: "Esiste già una categoria con questo nome dello stesso tipo, entrata o uscita.")
            } catch {
                saveError = String(localized: "Salvataggio non riuscito. Riprova.")
            }
        }
    }
}

/// Nome, tipo, colore e saldo iniziale di un conto (§ 8.6, MIGLIORIE-GRAFICHE C3).
struct AccountEditor: View {
    struct Values {
        let name: String
        let initialBalance: Int64
        let kind: AccountKind
        let color: CategoryColor
    }

    @State private var name: String
    @State private var balanceText: String
    @State private var kind: AccountKind
    @State private var color: CategoryColor
    private let initial: (name: String, balanceText: String, kind: AccountKind, color: CategoryColor)
    private let currency: String
    private let isNew: Bool
    private let onSave: @MainActor (Values) async throws -> Void
    @State private var saveError: String?
    @Environment(\.dismiss) private var dismiss

    /// Un conto nuovo: corrente, con il colore del tipo.
    init(newIn currency: String, onSave: @escaping @MainActor (Values) async throws -> Void) {
        self.init(
            name: "", initialBalance: 0, kind: .checking, color: AccountKind.checking.defaultColor,
            currency: currency, isNew: true, onSave: onSave
        )
    }

    init(account: Account, onSave: @escaping @MainActor (Values) async throws -> Void) {
        self.init(
            name: account.name, initialBalance: account.initialBalance, kind: account.kind, color: account.color,
            currency: account.currency, isNew: false, onSave: onSave
        )
    }

    private init(
        name: String,
        initialBalance: Int64,
        kind: AccountKind,
        color: CategoryColor,
        currency: String,
        isNew: Bool,
        onSave: @escaping @MainActor (Values) async throws -> Void
    ) {
        let balanceText = AmountInput.text(minorUnits: initialBalance)
        _name = State(initialValue: name)
        _balanceText = State(initialValue: balanceText)
        _kind = State(initialValue: kind)
        _color = State(initialValue: color)
        initial = (name, balanceText, kind, color)
        self.currency = currency
        self.isNew = isNew
        self.onSave = onSave
    }

    var body: some View {
        EditorForm(
            title: isNew ? "Nuovo conto" : "Modifica conto",
            canSave: canSave,
            hasChanges: name != initial.name || balanceText != initial.balanceText
                || kind != initial.kind || color != initial.color,
            saveError: saveError,
            onSave: save
        ) {
            Section {
                HStack(spacing: 12) {
                    CategoryIcon(symbol: kind.symbol, color: color)
                    TextField("Nome", text: $name)
                }
                Picker("Tipo", selection: $kind) {
                    ForEach(AccountKind.allCases, id: \.self) { option in
                        Label(option.title, systemImage: option.symbol)
                            .tag(option)
                    }
                }
            }
            Section("Colore") {
                ColorGrid(selection: $color)
            }
            Section("Saldo iniziale in \(currency)") {
                TextField("Saldo iniziale", text: $balanceText)
                    .monospacedDigit()
                    #if os(iOS)
                    .keyboardType(.numbersAndPunctuation)
                    #endif
            }
        }
        // Il colore segue il tipo finché è quello proposto; uno scelto a mano resta.
        .onChange(of: kind) { oldKind, newKind in
            if color == oldKind.defaultColor { color = newKind.defaultColor }
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Il saldo iniziale può essere negativo (§ 6.2).
    private var balance: Int64? {
        let text = balanceText.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("-") {
            return AmountInput.minorUnits(from: String(text.dropFirst())).map { -$0 }
        }
        return AmountInput.minorUnits(from: text)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && balance != nil
    }

    private func save() {
        guard let balance else { return }
        let values = Values(name: trimmedName, initialBalance: balance, kind: kind, color: color)
        Task {
            do {
                try await onSave(values)
                dismiss()
            } catch RepositoryError.nameInUse {
                saveError = String(localized: "Esiste già un conto con questo nome.")
            } catch {
                saveError = String(localized: "Salvataggio non riuscito. Riprova.")
            }
        }
    }
}

/// Modulo degli editor del catalogo: come gli editor dei movimenti (PIANO-GRAFICA § 2.6), con le modifiche
/// non salvate non si chiude trascinando e Annulla chiede conferma.
private struct EditorForm<Content: View>: View {
    let title: LocalizedStringKey
    let canSave: Bool
    let hasChanges: Bool
    /// Il motivo dell'ultimo salvataggio non riuscito, sotto il modulo.
    let saveError: String?
    let onSave: () -> Void
    @ViewBuilder let content: Content
    @State private var isConfirmingDiscard = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                content
                if let saveError {
                    Text(verbatim: saveError)
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla", action: cancel)
                        .keyboardShortcut(.cancelAction)
                        .confirmationDialog(
                            "Scartare le modifiche?",
                            isPresented: $isConfirmingDiscard,
                            titleVisibility: .visible
                        ) {
                            Button("Scarta", role: .destructive) { dismiss() }
                            Button("Continua a modificare", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva", action: onSave)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canSave)
                }
            }
        }
        .interactiveDismissDisabled(hasChanges)
        .sheetFrame()
    }

    private func cancel() {
        if hasChanges {
            isConfirmingDiscard = true
        } else {
            dismiss()
        }
    }
}

#if os(macOS)
/// I pulsanti + e − sotto un elenco, come nelle Impostazioni di sistema del Mac (MIGLIORIE-GRAFICHE M3).
/// Il + è passato da fuori: per le categorie è un menu che chiede il tipo.
private struct AddRemoveBar<AddButton: View>: View {
    let removeTitle: LocalizedStringKey
    let isRemoveDisabled: Bool
    let onRemove: () -> Void
    @ViewBuilder let addButton: AddButton

    var body: some View {
        HStack(spacing: 0) {
            addButton
                .frame(width: 26, height: 22)
            Divider()
                .frame(height: 14)
            Button(action: onRemove) {
                Image(systemName: "minus")
                    .frame(width: 26, height: 22)
                    .contentShape(Rectangle())
            }
            .disabled(isRemoveDisabled)
            .accessibilityLabel(removeTitle)
            .keyboardShortcut(.delete, modifiers: [])
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(.background.secondary)
        .overlay(alignment: .top) { Divider() }
    }
}
#endif

/// La rimozione di un conto con ancora liquidità o asset, letti al momento della richiesta (§ 8.6, § 8.9). La stessa
/// in Gestisci conti e, sul Mac, nell'inspector del conto, nel menu Conto e nella sidebar (MIGLIORIE-GRAFICHE M5).
struct AccountRemoval: Identifiable {
    let account: Account
    let balance: Int64
    /// Valore degli asset posseduti; `nil` se il conto non ne ha (§ 8.9).
    let assetsValue: Int64?

    var id: AccountID { account.id }

    /// Con asset il conto si archivia: il repository non cancella un conto che ne ha (§ 6.1).
    var title: LocalizedStringKey {
        assetsValue == nil ? "Il conto ha ancora un saldo" : "Il conto ha ancora degli asset"
    }

    var message: String {
        let currency = account.currency
        let amount = MoneyFormat.string(minorUnits: balance, currency: currency)
        guard let assetsValue else {
            return String(localized: "Su questo conto restano \(amount). Prima di rimuoverlo puoi trasferirli su un altro conto.")
        }
        let assets = MoneyFormat.string(minorUnits: assetsValue, currency: currency)
        if balance == 0 {
            return String(localized: "Su questo conto ci sono asset per \(assets). Il conto verrà archiviato e il loro valore resta nel patrimonio.")
        }
        return String(localized: "Su questo conto restano \(amount) e asset per \(assets). Puoi trasferire la liquidità su un altro conto; il conto verrà archiviato e gli asset restano nel patrimonio.")
    }

    /// Con un saldo diverso da zero o con asset posseduti serve un avviso prima, e per la liquidità si propone di
    /// trasferirla; `nil` se si può rimuovere subito. Il saldo si legge adesso: quello già mostrato potrebbe non
    /// essere ancora arrivato.
    static func check(_ account: Account, movements: any MovementRepository) async throws -> AccountRemoval? {
        let current = try await movements.observeBalances().currentValue()
        let found = current.first { $0.account.id == account.id }
        let balance = found?.balance ?? 0
        let assetsValue = found.flatMap { $0.hasAssets ? $0.assetsValue : nil }
        guard balance != 0 || assetsValue != nil else { return nil }
        return AccountRemoval(account: account, balance: balance, assetsValue: assetsValue)
    }

    static func failureMessage(for error: any Error) -> String {
        if case RepositoryError.lastActiveAccount = error {
            return String(localized: "Serve almeno un conto attivo: aggiungine un altro prima di rimuovere questo.")
        }
        return String(localized: "Operazione non riuscita.")
    }
}
