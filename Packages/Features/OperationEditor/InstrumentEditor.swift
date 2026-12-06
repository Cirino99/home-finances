import Core
import DesignSystem
import Foundation
import Observation
import SwiftUI

// MARK: Modelli

/// Nuovo strumento dell'anagrafica, o nome, simbolo e tipo di uno esistente (PIANO-ANAGRAFICA-ASSET § 2.6).
/// Le modifiche valgono per tutti i conti che hanno lo strumento.
@MainActor
@Observable
public final class InstrumentEditorModel {
    public enum LoadState: Equatable {
        case loading
        case ready
        case failed
    }

    public enum SaveError: Equatable {
        /// C'è già uno strumento con lo stesso nome e lo stesso simbolo.
        case alreadyExists
        case other
    }

    public let instrumentID: InstrumentID?
    public var name = ""
    public var symbol = ""
    public var kind = AssetKind.etf

    public private(set) var loadState = LoadState.loading
    public private(set) var isSaving = false
    public private(set) var saveError: SaveError?
    /// Lo strumento creato, dopo un salvataggio riuscito.
    public private(set) var created: Instrument?

    private var initialDraft: InstrumentDraft?
    private let instruments: any InstrumentRepository

    /// `instrumentID` nullo per uno strumento nuovo.
    public init(instrumentID: InstrumentID?, instruments: any InstrumentRepository) {
        self.instrumentID = instrumentID
        self.instruments = instruments
    }

    public var isEditing: Bool {
        instrumentID != nil
    }

    public var canSave: Bool {
        loadState == .ready && !isSaving && (try? draft.validate()) != nil
    }

    public var hasChanges: Bool {
        initialDraft.map { $0 != draft } ?? false
    }

    public var isNameTooLong: Bool {
        draft.normalizedName.count > InstrumentDraft.maxNameLength
    }

    public func load() async {
        guard let instrumentID else {
            initialDraft = draft
            loadState = .ready
            return
        }
        do {
            guard let summary = try await instruments.observeInstrument(instrumentID).currentValue() else {
                loadState = .failed
                return
            }
            name = summary.instrument.name
            symbol = summary.instrument.symbol ?? ""
            kind = summary.instrument.kind
            initialDraft = draft
            loadState = .ready
        } catch {
            loadState = .failed
        }
    }

    public func save() async -> Bool {
        guard canSave else { return false }
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        do {
            if let instrumentID {
                try await instruments.updateInstrument(instrumentID, with: draft)
            } else {
                created = try await instruments.createInstrument(draft)
            }
            return true
        } catch InstrumentError.alreadyExists {
            saveError = .alreadyExists
        } catch {
            saveError = .other
        }
        return false
    }

    private var draft: InstrumentDraft {
        InstrumentDraft(name: name, symbol: symbol, kind: kind)
    }
}

/// "Aggiorna prezzo" di uno strumento (PIANO-ANAGRAFICA-ASSET § 2.4): prezzo per unità, fino a 8 decimali,
/// e la data a cui vale. Va nello storico e vale per tutti i conti.
@MainActor
@Observable
public final class InstrumentPriceModel {
    public enum LoadState: Equatable {
        case loading
        case ready
        case failed
    }

    public let instrumentID: InstrumentID
    public var priceText = ""
    public var date: Date

    public private(set) var loadState = LoadState.loading
    public private(set) var isSaving = false
    public private(set) var saveFailed = false
    public private(set) var summary: InstrumentSummary?

    private var initialPriceText = ""
    private let instruments: any InstrumentRepository
    private let calendar: Calendar

    public init(instrumentID: InstrumentID, instruments: any InstrumentRepository, now: Date = Date(), calendar: Calendar = .current) {
        self.instrumentID = instrumentID
        self.instruments = instruments
        self.calendar = calendar
        date = now
    }

    public var price: Int64? {
        AssetUnitsInput.units(from: priceText)
    }

    /// Valore delle quote di tutti i conti con il prezzo scritto, per vedere subito l'effetto.
    public var previewValue: Int64? {
        guard let price, let summary, summary.isOpen else { return nil }
        return MinorUnits.rounding(AssetUnits.decimal(summary.quantity) * AssetUnits.decimal(price))
    }

    public var canSave: Bool {
        loadState == .ready && !isSaving && price != nil
    }

    public var hasChanges: Bool {
        loadState == .ready && priceText != initialPriceText
    }

    public func load() async {
        do {
            guard let summary = try await instruments.observeInstrument(instrumentID).currentValue() else {
                loadState = .failed
                return
            }
            self.summary = summary
            priceText = summary.currentPrice.map { AssetUnitsInput.text(units: $0.price) } ?? ""
            initialPriceText = priceText
            loadState = .ready
        } catch {
            loadState = .failed
        }
    }

    public func save() async -> Bool {
        guard canSave, let price else { return false }
        isSaving = true
        saveFailed = false
        defer { isSaving = false }
        do {
            try await instruments.setPrice(instrumentID, price: price, date: Day(containing: date, calendar: calendar))
            return true
        } catch {
            saveFailed = true
            return false
        }
    }
}

// MARK: Viste

/// Nuovo strumento o modifica di uno esistente (PIANO-ANAGRAFICA-ASSET § 2.6).
public struct InstrumentEditorView: View {
    @State private var model: InstrumentEditorModel
    @State private var isConfirmingDiscard = false
    @Environment(\.dismiss) private var dismiss
    private let onSaved: () -> Void

    public init(model: InstrumentEditorModel, onSaved: @escaping () -> Void) {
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
                    ContentUnavailableView("Strumento non disponibile", systemImage: "exclamationmark.triangle")
                case .ready:
                    Form {
                        Section {
                            TextField("Nome", text: $model.name, prompt: Text("Vanguard FTSE All-World"))
                            TextField("Simbolo", text: $model.symbol, prompt: Text(verbatim: "VWCE"))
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
                            VStack(alignment: .leading, spacing: 4) {
                                if model.isNameTooLong {
                                    Text("Massimo \(InstrumentDraft.maxNameLength) caratteri.")
                                        .foregroundStyle(.red)
                                }
                                Text("Nome e simbolo sono obbligatori, e insieme identificano lo strumento.")
                                if model.isEditing {
                                    Text("Vale per tutti i conti che hanno questo strumento.")
                                }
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
                }
            }
            .navigationTitle(model.isEditing ? "Modifica strumento" : "Nuovo strumento")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla", action: cancel)
                        .keyboardShortcut(.cancelAction)
                        .confirmationDialog("Scartare le modifiche?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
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
        .sheetFrame(.compact)
        .task {
            await model.load()
        }
    }

    private func message(for error: InstrumentEditorModel.SaveError) -> String {
        switch error {
        case .alreadyExists:
            String(localized: "Esiste già uno strumento con questo nome e questo simbolo.")
        case .other:
            String(localized: "Salvataggio non riuscito. Riprova.")
        }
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

/// "Aggiorna prezzo" di uno strumento, con il valore delle quote di tutti i conti al nuovo prezzo.
public struct InstrumentPriceView: View {
    @State private var model: InstrumentPriceModel
    @State private var isConfirmingDiscard = false
    @Environment(\.dismiss) private var dismiss
    private let onSaved: () -> Void

    public init(model: InstrumentPriceModel, onSaved: @escaping () -> Void) {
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
                    ContentUnavailableView("Strumento non disponibile", systemImage: "exclamationmark.triangle")
                case .ready:
                    Form {
                        Section {
                            if let instrument = model.summary?.instrument {
                                LabeledContent("Strumento", value: instrument.symbol.map { "\($0) · \(instrument.name)" } ?? instrument.name)
                            }
                            DecimalField("Prezzo per unità", text: $model.priceText)
                            DateField("Data", selection: $model.date)
                        } footer: {
                            VStack(alignment: .leading, spacing: 4) {
                                if let value = model.previewValue, let currency = model.summary?.instrument.currency {
                                    Text("Valore su tutti i conti: \(MoneyFormat.string(minorUnits: value, currency: currency))")
                                }
                                Text("Vale per tutti i conti che hanno questo strumento.")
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
                    Button("Annulla", action: cancel)
                        .keyboardShortcut(.cancelAction)
                        .confirmationDialog("Scartare le modifiche?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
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
        .sheetFrame(.compact)
        .task {
            await model.load()
        }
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
