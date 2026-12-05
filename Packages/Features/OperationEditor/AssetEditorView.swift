import Core
import DesignSystem
import SwiftUI

/// Modifica di nome, simbolo e tipo di un asset (§ 8.9).
public struct AssetEditorView: View {
    @State private var model: AssetEditorModel
    @Environment(\.dismiss) private var dismiss
    private let onSaved: () -> Void

    public init(model: AssetEditorModel, onSaved: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onSaved = onSaved
    }

    public var body: some View {
        @Bindable var model = model
        NavigationStack {
            Group {
                switch model.loadState {
                case .loading:
                    ProgressView()
                case .failed:
                    ContentUnavailableView("Asset non disponibile", systemImage: "exclamationmark.triangle")
                case .ready:
                    Form {
                        Section {
                            TextField("Nome", text: $model.name)
                            TextField("Simbolo (facoltativo)", text: $model.symbol)
                                #if os(iOS)
                                .textInputAutocapitalization(.characters)
                                #endif
                                .autocorrectionDisabled()
                            Picker("Tipo", selection: $model.kind) {
                                ForEach(AssetKind.allCases, id: \.self) { kind in
                                    Label { Text(kind.title) } icon: { Image(systemName: kind.symbolName) }
                                        .tag(kind)
                                }
                            }
                        } footer: {
                            if model.saveFailed {
                                Text("Salvataggio non riuscito. Riprova.")
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                    .formStyle(.grouped)
                }
            }
            .navigationTitle("Modifica asset")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        Task {
                            if await model.save() {
                                onSaved()
                                dismiss()
                            }
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canSave)
                }
            }
        }
        .interactiveDismissDisabled(model.hasChanges)
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 300)
        #endif
        .task {
            await model.load()
        }
    }
}

/// "Aggiorna prezzo" (§ 8.9), con il valore della posizione al nuovo prezzo.
public struct AssetPriceView: View {
    @State private var model: AssetPriceModel
    @Environment(\.dismiss) private var dismiss
    private let onSaved: () -> Void

    public init(model: AssetPriceModel, onSaved: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onSaved = onSaved
    }

    public var body: some View {
        @Bindable var model = model
        NavigationStack {
            Group {
                switch model.loadState {
                case .loading:
                    ProgressView()
                case .failed:
                    ContentUnavailableView("Asset non disponibile", systemImage: "exclamationmark.triangle")
                case .ready:
                    Form {
                        Section {
                            if let holding = model.holding {
                                LabeledContent("Asset", value: holding.asset.symbol.map { "\($0) · \(holding.asset.name)" } ?? holding.asset.name)
                            }
                            DecimalField("Prezzo per unità", text: $model.priceText)
                            DateField("Data", selection: $model.date)
                        } footer: {
                            if let value = model.previewValue, let holding = model.holding, holding.position.isOpen {
                                Text("Valore della posizione: \(MoneyFormat.string(minorUnits: value, currency: holding.asset.currency))")
                            }
                        }
                        if model.saveFailed {
                            Section {
                                Text("Salvataggio non riuscito. Riprova.")
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                    .formStyle(.grouped)
                }
            }
            .navigationTitle("Aggiorna prezzo")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        Task {
                            if await model.save() {
                                onSaved()
                                dismiss()
                            }
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canSave)
                }
            }
        }
        .interactiveDismissDisabled(model.hasChanges)
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 300)
        #endif
        .task {
            await model.load()
        }
    }
}
