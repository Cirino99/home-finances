import AppSecurity
import DesignSystem
import SwiftUI

/// Sblocco con biometria o PIN (§ 8.1). Nessun dato finanziario è visibile qui.
struct LockScreen: View {
    let appLock: AppLock
    @Environment(\.scenePhase) private var scenePhase
    @State private var pin = ""
    @State private var failureCount = 0
    @State private var lastAttemptFailed = false
    @State private var isConfirmingReset = false
    @State private var resetFailed = false

    var body: some View {
        Group {
            // L'orologio che aggiorna ogni secondo serve solo durante l'attesa dopo troppi PIN errati.
            if let lockedUntil = appLock.lockedUntil {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    content(remaining: lockedUntil.timeIntervalSince(context.date))
                }
            } else {
                content(remaining: 0)
            }
        }
        .alert("PIN non reimpostato", isPresented: $resetFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Non è stato possibile confermare la tua identità o cancellare i dati. Il PIN non è cambiato: riprova.")
        }
        .task(id: scenePhase) {
            // Al ritorno in primo piano, non durante il passaggio in background.
            if scenePhase == .active {
                await appLock.promptBiometricsIfNeeded()
            }
        }
    }

    private func content(remaining: TimeInterval) -> some View {
        VStack(spacing: 32) {
            VStack(spacing: 12) {
                HeroSymbol("lock.fill")
                Text("Inserisci il PIN")
                    .font(.title2.bold())
                status(remaining: remaining)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 44, alignment: .top)
            }

            PINEntryView(
                pin: $pin,
                isEnabled: remaining <= 0 && !appLock.isBusy && appLock.loadError == nil,
                failureCount: failureCount,
                onComplete: submit
            ) {
                if appLock.isBiometricUnlockEnabled {
                    Button {
                        Task { await appLock.unlockWithBiometrics() }
                    } label: {
                        Image(systemName: appLock.biometry.symbolName)
                            .font(.title)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(appLock.isBusy)
                    .accessibilityLabel("Usa \(appLock.biometry.displayName)")
                }
            }

            if appLock.canResetForgottenPIN {
                Button("Hai dimenticato il PIN?") { isConfirmingReset = true }
                    .buttonStyle(.borderless)
                    .font(.callout)
                    // Sul pulsante: su iOS 26 la conferma è un popover che punta a chi la apre.
                    .confirmationDialog(
                        appLock.forgottenPINResetErasesData ? "Cancellare tutti i dati?" : "Reimpostare il PIN?",
                        isPresented: $isConfirmingReset,
                        titleVisibility: .visible
                    ) {
                        if appLock.forgottenPINResetErasesData {
                            Button("Cancella i dati e scegli un nuovo PIN", role: .destructive, action: resetPIN)
                        } else {
                            Button("Continua", action: resetPIN)
                        }
                    } message: {
                        if appLock.forgottenPINResetErasesData {
                            // § 5.2 e § 5.7: i dati sono cifrati con una chiave che solo il PIN apre.
                            Text("Senza il PIN i dati non si possono aprire: sono cifrati, e nessuno può recuperarli. Puoi cancellarli, con le loro copie di sicurezza, e ricominciare con un nuovo PIN. Poi potrai importare un file esportato in precedenza. L'operazione non si può annullare.")
                        } else {
                            Text("Questa app non contiene dati. Dopo aver confermato la tua identità potrai scegliere un nuovo PIN.")
                        }
                    }
            }
        }
        .padding()
        .scrollsIfNeeded()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func status(remaining: TimeInterval) -> some View {
        if appLock.loadError != nil {
            Text("Impossibile leggere le credenziali. Sblocca il dispositivo e riprova.")
                .foregroundStyle(.red)
        } else if remaining > 0 {
            Text("Troppi tentativi errati.\n\(Self.retryMessage(remaining: remaining))")
                .foregroundStyle(.red)
        } else if lastAttemptFailed {
            Text("PIN errato")
                .foregroundStyle(.red)
        } else {
            Text(" ")
        }
    }

    private func resetPIN() {
        Task {
            do {
                try await appLock.resetForgottenPIN()
            } catch {
                resetFailed = true
            }
        }
    }

    private func submit(_ entered: String) {
        Task {
            let result = await appLock.unlock(withPIN: entered)
            pin = ""
            switch result {
            case .wrong, .lockedOut:
                lastAttemptFailed = true
                failureCount += 1
                announceFailure()
            case .success, nil:
                lastAttemptFailed = false
            }
        }
    }

    /// Chi usa VoiceOver non vede i pallini scuotersi né il testo rosso: l'esito si annuncia.
    private func announceFailure() {
        let message: String
        if let lockedUntil = appLock.lockedUntil, lockedUntil > Date() {
            message = String(localized: "Troppi tentativi errati. \(Self.retryMessage(remaining: lockedUntil.timeIntervalSinceNow))")
        } else {
            message = String(localized: "PIN errato")
        }
        AccessibilityNotification.Announcement(message).post()
    }

    static func retryMessage(remaining: TimeInterval) -> String {
        let minutes = Int((remaining / 60).rounded(.up))
        return minutes == 1
            ? String(localized: "Riprova tra 1 minuto")
            : String(localized: "Riprova tra \(minutes) minuti")
    }
}
