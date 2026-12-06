import Core
import DesignSystem
import SwiftUI

/// Compra, Vendi, Aggiungi asset posseduto e la loro modifica (§ 8.9). Presentato nello sheet degli editor.
public struct AssetTradeEditorView: View {
    @State private var model: AssetTradeEditorModel
    @State private var isConfirmingDiscard = false
    @Environment(\.dismiss) private var dismiss
    private let onSaved: () -> Void

    public init(model: AssetTradeEditorModel, onSaved: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onSaved = onSaved
    }

    public var body: some View {
        NavigationStack {
            content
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
                        Button("Salva", action: save)
                            .keyboardShortcut(.defaultAction)
                            .disabled(!model.canSave)
                    }
                }
        }
        .interactiveDismissDisabled(model.hasChanges)
        .sheetFrame()
        .task {
            await model.load()
        }
    }

    private var title: LocalizedStringKey {
        switch (model.kind, model.isEditing) {
        case (.buy, false): "Compra"
        case (.sell, false): "Vendi"
        case (.opening, false): "Aggiungi asset posseduto"
        case (.buy, true): "Modifica acquisto"
        case (.sell, true): "Modifica vendita"
        case (.opening, true): "Modifica asset posseduto"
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
                "Movimento non disponibile",
                systemImage: "exclamationmark.triangle",
                description: Text("Non è stato possibile caricare i dati.")
            )
        case .ready where model.assetChoice == nil:
            ContentUnavailableView(
                "Nessun asset da vendere",
                systemImage: "chart.line.uptrend.xyaxis",
                description: Text("In questo conto non ci sono asset posseduti.")
            )
        case .ready:
            form
        }
    }

    private var form: some View {
        @Bindable var model = model
        return Form {
            assetSection

            Section {
                DecimalField("Quantità", text: $model.quantityText)
                DecimalField(model.kind == .opening ? "Prezzo medio di carico" : "Prezzo unitario", text: $model.priceText)
                // Un campo come quantità e prezzo, non quello grande dell'importo (PIANO-GRAFICA § 2.6):
                // qui il totale è una riga del calcolo, non il dato principale del modulo.
                DecimalField(
                    model.kind == .opening ? "Costo totale" : "Totale",
                    text: Binding(get: { model.totalText }, set: { model.setTotal($0) }),
                    prompt: AmountInput.text(minorUnits: 0)
                )
                if model.isTotalEdited {
                    Button("Ricalcola dal prezzo", systemImage: "arrow.clockwise", action: model.recalculateTotalFromPrice)
                }
            } footer: {
                limitsFooter
            }

            Section {
                DateField("Data", selection: $model.date)
            }

            Section {
                TextField("Nota", text: $model.note, axis: .vertical)
                    .lineLimit(1...4)
            } footer: {
                if model.note.count > AssetTradeDraft.maxNoteLength {
                    Text("Massimo \(AssetTradeDraft.maxNoteLength) caratteri.")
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

    @ViewBuilder
    private var assetSection: some View {
        @Bindable var model = model
        Section {
            if model.isEditing, let holding = model.selectedHolding {
                LabeledContent("Strumento", value: assetLabel(holding.asset))
            } else {
                // Prima gli strumenti del conto, poi gli altri dell'anagrafica, poi uno nuovo (PIANO-ANAGRAFICA-ASSET § 2.6).
                Picker("Strumento", selection: $model.assetChoice) {
                    if !model.selectableAssets.isEmpty {
                        Section("In questo conto") {
                            ForEach(model.selectableAssets) { holding in
                                Text(verbatim: assetLabel(holding.asset))
                                    .tag(Optional(AssetTradeEditorModel.AssetChoice.existing(holding.asset.id)))
                            }
                        }
                    }
                    if !model.otherInstruments.isEmpty {
                        Section("Altri strumenti") {
                            ForEach(model.otherInstruments) { instrument in
                                Text(verbatim: instrumentLabel(instrument))
                                    .tag(Optional(AssetTradeEditorModel.AssetChoice.instrument(instrument.id)))
                            }
                        }
                    }
                    if model.canCreateAsset {
                        Text("Nuovo strumento").tag(Optional(AssetTradeEditorModel.AssetChoice.new))
                    }
                }
            }
            if model.isNewAsset {
                TextField("Nome", text: $model.newAssetName, prompt: Text("Vanguard FTSE All-World"))
                TextField("Simbolo", text: $model.newAssetSymbol, prompt: Text(verbatim: "VWCE"))
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    #endif
                    .autocorrectionDisabled()
                Picker("Tipo", selection: $model.newAssetKind) {
                    ForEach(AssetKind.allCases, id: \.self) { kind in
                        Label { Text(kind.title) } icon: { Image(systemName: kind.symbolName) }
                            .tag(kind)
                    }
                }
            }
        } footer: {
            if model.isNewAsset, model.newAssetName.count > AssetDraft.maxNameLength {
                Text("Massimo \(AssetDraft.maxNameLength) caratteri.")
                    .foregroundStyle(.red)
            } else if let existing = model.matchingInstrument {
                // Stessi nome e simbolo: non nasce un doppione, si usa quello dell'anagrafica.
                Text("\(instrumentLabel(existing)) c'è già tra gli strumenti: verrà usato quello.")
            }
        }
    }

    /// Liquidità disponibile, quantità posseduta o, per un asset già posseduto, che la liquidità non cambia.
    @ViewBuilder
    private var limitsFooter: some View {
        switch model.kind {
        case .buy:
            if let available = model.availableLiquidity, let currency = model.currency {
                Text("Liquidità disponibile: \(MoneyFormat.string(minorUnits: available, currency: currency))")
                    .foregroundStyle(model.exceedsLiquidity ? Color.red : Color.secondary)
            }
        case .sell:
            if let available = model.availableQuantity {
                Text("Posseduti: \(AssetUnitsFormat.quantity(available))")
                    .foregroundStyle(model.exceedsQuantity ? Color.red : Color.secondary)
            }
        case .opening:
            Text("Non cambia la liquidità del conto.")
        }
    }

    private func message(for error: AssetTradeEditorModel.SaveError) -> String {
        switch error {
        case .insufficientLiquidity(let available):
            let amount = model.currency.map { MoneyFormat.string(minorUnits: available, currency: $0) } ?? ""
            return String(localized: "L'acquisto supera la liquidità del conto (\(amount)).")
        case .insufficientQuantity(let available):
            return String(localized: "In quella data erano posseduti \(AssetUnitsFormat.quantity(available)): la vendita, o una successiva, li supererebbe.")
        case .assetArchived:
            return String(localized: "L'asset è archiviato: non si può comprare.")
        case .other:
            return String(localized: "Salvataggio non riuscito. Riprova.")
        }
    }

    private func instrumentLabel(_ instrument: Instrument) -> String {
        instrument.symbol.map { "\($0) · \(instrument.name)" } ?? instrument.name
    }

    private func assetLabel(_ asset: Asset) -> String {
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
