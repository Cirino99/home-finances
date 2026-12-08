#if os(macOS)
import AppKit
import AppSecurity
import Core
import SwiftUI

/// Impostazioni del Mac nella scena `Settings` (MIGLIORIE-GRAFICHE M3): un riquadro per scheda nella toolbar,
/// con il titolo della finestra uguale al riquadro e nessuna navigazione all'interno. Versione e licenze stanno
/// nella finestra "Informazioni su Home Finances" (`ThirdPartyCredits`). Su iPhone e iPad resta `SettingsView`.
public struct MacSettingsView: View {
    /// Ricordato tra un'apertura e l'altra, come nelle Impostazioni di sistema.
    private enum Pane: String {
        case general
        case security
        case data
        case accounts
        case categories
    }

    private let appLock: AppLock
    private let categories: any CategoryRepository
    private let accounts: any AccountRepository
    private let transfers: any TransferRepository
    private let movements: any MovementRepository
    private let hasBackup: Bool
    @Binding private var isIncludedInSystemBackup: Bool
    @AppStorage("macSettingsPane") private var pane = Pane.general
    @State private var currency: String?

    public init(
        appLock: AppLock,
        categories: any CategoryRepository,
        accounts: any AccountRepository,
        transfers: any TransferRepository,
        movements: any MovementRepository,
        hasBackup: Bool,
        isIncludedInSystemBackup: Binding<Bool>
    ) {
        self.appLock = appLock
        self.categories = categories
        self.accounts = accounts
        self.transfers = transfers
        self.movements = movements
        self.hasBackup = hasBackup
        _isIncludedInSystemBackup = isIncludedInSystemBackup
    }

    public var body: some View {
        TabView(selection: $pane) {
            Tab("Generale", systemImage: "gearshape", value: Pane.general) {
                GeneralPane(currency: currency)
            }
            Tab("Sicurezza", systemImage: "lock", value: Pane.security) {
                SecurityPane(appLock: appLock)
            }
            Tab("Dati", systemImage: "externaldrive", value: Pane.data) {
                DataPane(hasBackup: hasBackup, isIncludedInSystemBackup: $isIncludedInSystemBackup)
            }
            Tab("Conti", systemImage: "building.columns", value: Pane.accounts) {
                AccountsCatalogView(repository: accounts, transfers: transfers, movements: movements, currency: currency)
                    .padding()
                    .frame(width: 520, height: 420)
            }
            Tab("Categorie", systemImage: "square.grid.2x2", value: Pane.categories) {
                CategoriesView(repository: categories)
                    .padding()
                    .frame(width: 520, height: 480)
            }
        }
        .task {
            do {
                for try await value in accounts.observeAccounts(includingArchived: true) {
                    currency = value.first?.currency
                }
            } catch {
                currency = nil
            }
        }
    }
}

/// Valuta e privacy. La valuta si sceglie una volta, alla creazione del database (§ 6.1).
private struct GeneralPane: View {
    let currency: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Valuta", value: currency ?? "—")
            } footer: {
                Text("I tuoi dati non lasciano mai questo dispositivo.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Sblocco, blocco per inattività e PIN (§ 5.4, § 8.6).
private struct SecurityPane: View {
    let appLock: AppLock
    @AppStorage(AutoLockTimeout.storageKey) private var autoLockTimeout = AutoLockTimeout.default
    @State private var isChangingPIN = false

    var body: some View {
        Form {
            Section {
                if appLock.biometry != .unavailable {
                    BiometricUnlockToggle(appLock: appLock, title: "Sblocca con \(appLock.biometry.displayName)")
                }
                Picker("Blocca dopo un periodo di inattività", selection: $autoLockTimeout) {
                    ForEach(AutoLockTimeout.allCases, id: \.self) { timeout in
                        Text(timeout.rawValue == 1 ? "1 minuto" : "\(timeout.rawValue) minuti").tag(timeout)
                    }
                }
                .pickerStyle(.menu)
                LabeledContent("PIN") {
                    Button("Cambia PIN…") { isChangingPIN = true }
                }
            } header: {
                Text("Sblocco")
            } footer: {
                Text("L'app si blocca anche quando il Mac va in stop o lo schermo si blocca.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $isChangingPIN) {
            ChangePINView(appLock: appLock)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Annulla") { isChangingPIN = false }
                    }
                }
                .frame(width: 420, height: 460)
        }
    }
}

/// Backup di sistema, export e import (§ 5.5, § 10). Le stesse azioni sono anche nel menu Archivio.
private struct DataPane: View {
    let hasBackup: Bool
    @Binding var isIncludedInSystemBackup: Bool
    @State private var isConfirmingUndo = false
    @Environment(AppRouter.self) private var router

    var body: some View {
        Form {
            Section {
                Toggle("Includi nei backup di Time Machine", isOn: $isIncludedInSystemBackup)
            } header: {
                Text("Backup")
            } footer: {
                Text(
                    isIncludedInSystemBackup
                        ? "I dati finiscono cifrati nei backup del Mac e di Time Machine. Un backup si apre solo su questo Mac: per spostare i dati usa Archivio › Esporta database…"
                        : "I dati non finiscono nei prossimi backup: se perdi il Mac li perdi, salvo aver esportato un file. I backup già fatti non cambiano."
                )
            }
            Section {
                LabeledContent("Database") {
                    HStack {
                        Button("Esporta…") { router.dataTransferRequest = .exportDatabase }
                        Button("Importa…") { router.dataTransferRequest = .importDatabase }
                    }
                }
                LabeledContent("Ultimo import") {
                    Button("Annulla import…") { isConfirmingUndo = true }
                        .disabled(!hasBackup)
                }
                LabeledContent("Movimenti") {
                    Button("Esporta CSV…") { router.dataTransferRequest = .exportCSV }
                }
            } header: {
                Text("Esporta e importa")
            } footer: {
                Text("Le stesse voci sono nel menu Archivio.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .confirmationDialog("Annullare l'ultimo import?", isPresented: $isConfirmingUndo, titleVisibility: .visible) {
            Button("Ripristina i dati precedenti", role: .destructive) { router.dataTransferRequest = .undoImport }
        } message: {
            Text("Torneranno i dati di prima dell'ultimo import. Le modifiche fatte dopo andranno perse.")
        }
    }
}

/// Le licenze delle componenti di terze parti nei Crediti di "Informazioni su Home Finances" (§ 3), che chiedono
/// di riportare l'avviso di copyright anche nella versione compilata.
public enum ThirdPartyCredits {
    @MainActor
    public static var attributedText: NSAttributedString {
        let text = NSMutableAttributedString()
        let body: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
        ]
        let heading: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
        ]
        let license: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        text.append(NSAttributedString(string: String(localized: "I tuoi dati non lasciano mai questo dispositivo.") + "\n\n", attributes: body))
        text.append(NSAttributedString(string: String(localized: "Home Finances usa queste componenti open source.") + "\n", attributes: body))
        for component in ThirdPartyComponent.all {
            text.append(NSAttributedString(string: "\n\(component.name) (\(component.licenseName))\n", attributes: heading))
            text.append(NSAttributedString(string: String(localized: component.purpose) + "\n\n", attributes: body))
            text.append(NSAttributedString(string: component.licenseText + "\n", attributes: license))
        }
        return text
    }
}
#endif
