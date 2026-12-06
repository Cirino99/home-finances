import Core
import DesignSystem
import SwiftUI

/// Trasferimento di quote di un asset verso un altro conto, e la sua modifica (PIANO-ASSET § 5.4).
public struct AssetTransferEditorView: View {
    @State private var model: AssetTransferEditorModel
    @State private var isConfirmingDiscard = false
    @Environment(\.dismiss) private var dismiss
    private let onSaved: () -> Void

    public init(model: AssetTransferEditorModel, onSaved: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onSaved = onSaved
    }

    public var body: some View {
        NavigationStack {
            content
                .navigationTitle(model.isEditing ? "Modifica trasferimento" : "Trasferisci asset")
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
                        Button("Salva", action: save)
                            .keyboardShortcut(.defaultAction)
                            .disabled(!model.canSave)
                    }
                }
        }
        .interactiveDismissDisabled(model.hasChanges)
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
        .task {
            await model.load()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.loadState {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            ContentUnavailableView(
                "Trasferimento non disponibile",
                systemImage: "exclamationmark.triangle",
                description: Text("Non è stato possibile caricare i dati.")
            )
        case .ready where model.hasNoTargetAccount:
            ContentUnavailableView(
                "Serve un altro conto",
                systemImage: "building.columns",
                description: Text("Per trasferire un asset serve un altro conto attivo con la stessa valuta. Aggiungilo in Impostazioni › Gestisci conti.")
            )
        case .ready:
            form
        }
    }

    private var form: some View {
        @Bindable var model = model
        return Form {
            if let source = model.source {
                Section("Da") {
                    LabeledContent("Asset", value: label(source.asset))
                    LabeledContent("Conto", value: source.accountName)
                }
            }

            Section {
                DecimalField("Quantità", text: $model.quantityText)
            } footer: {
                quantityFooter
            }

            Section {
                if model.isEditing {
                    if let target = model.fixedTarget {
                        LabeledContent("Asset", value: label(target))
                    }
                    if let account = model.fixedTargetAccountName {
                        LabeledContent("Conto", value: account)
                    }
                } else {
                    Picker("Conto", selection: $model.targetAccountID) {
                        ForEach(model.targetAccounts) { account in
                            Text(verbatim: account.name).tag(Optional(account.id))
                        }
                    }
                    Picker("Asset", selection: $model.destination) {
                        ForEach(model.targetAssets) { holding in
                            Text(verbatim: label(holding.asset))
                                .tag(Optional(AssetTransferEditorModel.DestinationChoice.existing(holding.asset.id)))
                        }
                        Text("Nuovo asset").tag(Optional(AssetTransferEditorModel.DestinationChoice.new))
                    }
                }
            } header: {
                Text("A")
            } footer: {
                // "Nuovo asset" come nell'acquisto (PIANO-GRAFICA § 2.4): qui spiega che è una copia dell'origine.
                if !model.isEditing, model.destination == .new, let source = model.source {
                    Text("Una copia di \(label(source.asset)) su questo conto, con lo stesso nome, simbolo e tipo.")
                }
            }

            Section {
                DateField("Data", selection: $model.date)
            }

            Section {
                TextField("Nota", text: $model.note, axis: .vertical)
                    .lineLimit(1...4)
            } footer: {
                if model.note.count > AssetTransferDraft.maxNoteLength {
                    Text("Massimo \(AssetTransferDraft.maxNoteLength) caratteri.")
                        .foregroundStyle(.red)
                }
            }

            if let error = model.saveError {
                Section {
                    Text(message(for: error))
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDismissesKeyboard(.interactively)
    }

    /// Quote disponibili e prezzo medio che arriva a destinazione: si conserva (PIANO-ASSET § 5.1).
    @ViewBuilder
    private var quantityFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let available = model.availableQuantity {
                Text("Posseduti: \(AssetUnitsFormat.quantity(available))")
                    .foregroundStyle(model.exceedsQuantity ? Color.red : Color.secondary)
            }
            if let averageCost = model.averageCost, let currency = model.source?.asset.currency {
                Text("Arrivano con il prezzo medio di carico di \(averageCost.formatted(.currency(code: currency).precision(.fractionLength(2...AssetUnits.fractionDigits)))). La liquidità non cambia.")
            }
        }
    }

    private func message(for error: AssetTransferEditorModel.SaveError) -> String {
        switch error {
        case .insufficientQuantity(let available):
            String(localized: "In quella data erano possedute \(AssetUnitsFormat.quantity(available)) quote: il trasferimento, o un movimento successivo, le supererebbe.")
        case .destinationArchived:
            String(localized: "L'asset di destinazione è archiviato.")
        case .other:
            String(localized: "Salvataggio non riuscito. Riprova.")
        }
    }

    private func label(_ asset: Asset) -> String {
        asset.symbol.map { "\($0) · \(asset.name)" } ?? asset.name
    }

    private func cancel() {
        if model.hasChanges {
            isConfirmingDiscard = true
        } else {
            dismiss()
        }
    }

    private func save() {
        Task {
            if await model.save() {
                onSaved()
                dismiss()
            }
        }
    }
}
