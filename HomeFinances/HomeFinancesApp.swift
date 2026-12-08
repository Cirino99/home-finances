import AppSecurity
import Core
import Persistence
import SettingsFeature
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

@main
struct HomeFinancesApp: App {
    @State private var store: DatabaseStore
    @State private var appLock: AppLock
    @State private var router = AppRouter()

    init() {
        let bundleID = Bundle.main.bundleIdentifier ?? "HomeFinances"
        let store = DatabaseStore(bundleIdentifier: bundleID, deviceName: Self.deviceName)
        _store = State(initialValue: store)
        _appLock = State(initialValue: AppLock(
            store: KeychainStore(service: "\(bundleID).security"),
            authenticator: SystemBiometricAuthenticator(service: "\(bundleID).security"),
            hasExistingData: { store.hasExistingData },
            eraseData: { try store.eraseAllData() }
        ))
    }

    var body: some Scene {
        #if os(macOS)
        // Una sola finestra principale in v1 (§ 7.4).
        Window("Home Finances", id: "main") {
            AppRoot(store: store, appLock: appLock, router: router)
                .frame(minWidth: 760, minHeight: 500)
        }
        .commands {
            AppCommands(appLock: appLock, router: router)
        }

        // La scena `Settings` del Mac, con i riquadri a schede (MIGLIORIE-GRAFICHE M3): ⌘, e la voce
        // "Impostazioni…" del menu dell'app le dà il sistema. Senza navigazione all'interno, la toolbar centrata
        // di questa scena non è più un problema.
        Settings {
            MacSettingsRoot(store: store, appLock: appLock, router: router)
        }
        #else
        WindowGroup {
            AppRoot(store: store, appLock: appLock, router: router)
        }
        // Le scorciatoie valgono anche con una tastiera esterna su iPad (§ 7.4).
        .commands {
            AppCommands(appLock: appLock, router: router)
        }
        #endif
    }

    /// Per `last_modified_by`, mostrato nel confronto prima di un import (§ 10.4).
    private static var deviceName: String {
        #if os(macOS)
        Host.current().localizedName ?? "Mac"
        #else
        UIDevice.current.name
        #endif
    }
}

/// Voci di menu e scorciatoie (§ 7.4). Niente è attivo finché l'app è bloccata.
private struct AppCommands: Commands {
    let appLock: AppLock
    let router: AppRouter

    private var isLocked: Bool {
        appLock.phase != .unlocked
    }

    /// Il conto aperto dalla sidebar del Mac, se c'è.
    private var selectedAccount: AccountID? {
        guard router.selectedTab == .accounts, case .account(let id)? = router.accountsPath.first else { return nil }
        return id
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Nuova operazione") { router.newOperation() }
                .keyboardShortcut("n")
                .disabled(isLocked)
            Button("Nuovo trasferimento") { router.newTransfer() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(isLocked)
            #if os(macOS)
            Button("Esporta database…") { router.dataTransferRequest = .exportDatabase }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(isLocked)
            Button("Importa database…") { router.dataTransferRequest = .importDatabase }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(isLocked)
            #endif
        }
        CommandGroup(after: .textEditing) {
            Button("Cerca") { router.requestSearch() }
                .keyboardShortcut("f")
                .disabled(isLocked)
        }
        CommandGroup(before: .sidebar) {
            Button("Home") { router.selectedTab = .home }
                .keyboardShortcut("1")
                .disabled(isLocked)
            Button("Storico") { router.selectedTab = .history }
                .keyboardShortcut("2")
                .disabled(isLocked)
            Button("Conti") { router.selectedTab = .accounts }
                .keyboardShortcut("3")
                .disabled(isLocked)
            Divider()
        }
        #if os(macOS)
        // Le azioni del conto scelto nella sidebar (MIGLIORIE-GRAFICHE M5), come nel suo menu contestuale e nell'inspector.
        CommandMenu("Conto") {
            Button("Modifica conto…") { if let selectedAccount { router.accountAction = .edit(selectedAccount) } }
                .disabled(isLocked || selectedAccount == nil)
            Button("Trasferisci…") { if let selectedAccount { router.newTransfer(from: selectedAccount) } }
                .disabled(isLocked || selectedAccount == nil)
            Divider()
            Button("Rimuovi conto…") { if let selectedAccount { router.accountAction = .remove(selectedAccount) } }
                .disabled(isLocked || selectedAccount == nil)
        }
        #endif
        #if os(macOS)
        // Versione e licenze nella finestra standard "Informazioni su Home Finances" (M3).
        CommandGroup(replacing: .appInfo) {
            Button("Informazioni su Home Finances") {
                NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: ThirdPartyCredits.attributedText])
            }
        }
        CommandGroup(after: .appSettings) {
            Button("Blocca") { appLock.lock() }
                .keyboardShortcut("l", modifiers: [.command, .control])
                .disabled(isLocked)
        }
        #endif
    }
}
