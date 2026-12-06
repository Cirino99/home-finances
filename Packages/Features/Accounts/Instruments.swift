import Core
import DesignSystem
import Foundation
import Observation
import SwiftUI

// MARK: Modelli

/// L'anagrafica degli strumenti (PIANO-ANAGRAFICA-ASSET § 2.5): ognuno con il prezzo attuale e le quote di tutti
/// i conti. Si aggiorna da sola dopo ogni movimento e ogni prezzo.
@MainActor
@Observable
final class InstrumentsModel {
    private(set) var summaries: [InstrumentSummary] = []
    private(set) var hasLoaded = false
    private(set) var loadFailed = false

    private let instruments: any InstrumentRepository

    init(instruments: any InstrumentRepository) {
        self.instruments = instruments
    }

    var active: [InstrumentSummary] {
        summaries.filter { !$0.instrument.isArchived }
    }

    var archived: [InstrumentSummary] {
        summaries.filter(\.instrument.isArchived)
    }

    func observe() async {
        do {
            for try await value in instruments.observeInstruments(includingArchived: true) {
                summaries = value
                hasLoaded = true
            }
        } catch {
            loadFailed = true
        }
    }
}

/// Uno strumento con le sue posizioni nei conti e lo storico dei prezzi (PIANO-ANAGRAFICA-ASSET § 2.5).
@MainActor
@Observable
final class InstrumentDetailModel {
    let instrumentID: InstrumentID
    private(set) var summary: InstrumentSummary?
    private(set) var positions: [AssetHolding] = []
    private(set) var prices: [InstrumentPrice] = []
    private(set) var hasLoaded = false
    private(set) var loadFailed = false

    private let instruments: any InstrumentRepository

    init(instrumentID: InstrumentID, instruments: any InstrumentRepository) {
        self.instrumentID = instrumentID
        self.instruments = instruments
    }

    var isMissing: Bool {
        hasLoaded && summary == nil
    }

    /// Mai usato da un conto: si può eliminare. Altrimenti "Elimina" lo archivierebbe, e c'è già "Archivia".
    var canDelete: Bool {
        positions.isEmpty
    }

    /// Archiviare uno strumento ancora posseduto chiede conferma: le sue quote restano nel patrimonio.
    var archivingNeedsConfirmation: Bool {
        summary.map { !$0.instrument.isArchived && $0.isOpen } ?? false
    }

    func observeSummary() async {
        do {
            for try await value in instruments.observeInstrument(instrumentID) {
                summary = value
                hasLoaded = true
            }
        } catch {
            loadFailed = true
        }
    }

    func observePositions() async {
        do {
            for try await value in instruments.observePositions(instrumentID) {
                positions = value
            }
        } catch {
            loadFailed = true
        }
    }

    func observePrices() async {
        do {
            for try await value in instruments.observePrices(instrumentID) {
                prices = value
            }
        } catch {
            loadFailed = true
        }
    }

    func setArchived(_ isArchived: Bool) async throws {
        try await instruments.setArchived(instrumentID, isArchived: isArchived)
    }

    func remove() async throws -> RemovalOutcome {
        try await instruments.removeInstrument(instrumentID)
    }

    /// Solo i prezzi inseriti a mano: quelli dei movimenti seguono i movimenti.
    func deletePrice(_ price: InstrumentPrice) async throws {
        try await instruments.deleteManualPrice(instrumentID, date: price.date)
    }
}

// MARK: Elenco

/// L'anagrafica, dal tab Conti: gli strumenti attivi e, a richiesta, gli archiviati.
struct InstrumentsView: View {
    @State private var model: InstrumentsModel
    @State private var showsArchived = false
    @Environment(AppRouter.self) private var router

    init(instruments: any InstrumentRepository) {
        _model = State(initialValue: InstrumentsModel(instruments: instruments))
    }

    var body: some View {
        List {
            // Non un secondo "+" nella toolbar: su iPad e Mac ci sarebbe già quello dell'elenco dei conti.
            Section {
                Button("Nuovo strumento", systemImage: "plus") { router.editor = .newInstrument }
            } footer: {
                if model.hasLoaded, model.summaries.isEmpty {
                    Text("Gli strumenti nascono anche con il primo acquisto in un conto.")
                }
            }
            if !model.active.isEmpty {
                Section {
                    ForEach(model.active) { summary in
                        row(summary)
                    }
                } footer: {
                    Text("Il prezzo di uno strumento vale per tutti i conti che lo hanno.")
                }
            }
            if !model.archived.isEmpty {
                Section {
                    if showsArchived {
                        ForEach(model.archived) { summary in
                            row(summary)
                        }
                    }
                    Button(showsArchived ? "Nascondi archiviati" : "Mostra archiviati") {
                        withAnimation { showsArchived.toggle() }
                    }
                }
            }
        }
        .appListStyle()
        .overlay {
            if model.loadFailed, model.summaries.isEmpty {
                ContentUnavailableView(
                    "Dati non disponibili",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Non è stato possibile caricare gli strumenti.")
                )
            }
        }
        .navigationTitle("Strumenti")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await model.observe() }
    }

    private func row(_ summary: InstrumentSummary) -> some View {
        AccountsRouteRow(route: .instrument(summary.id), isSelectable: false) {
            InstrumentRow(summary: summary)
        }
    }
}

/// Uno strumento nell'anagrafica: prezzo attuale con la data, quote e valore su tutti i conti.
struct InstrumentRow: View {
    let summary: InstrumentSummary

    var body: some View {
        let instrument = summary.instrument
        MovementRowLayout(
            title: instrument.shortName,
            subtitle: subtitle,
            value: MoneyFormat.string(minorUnits: summary.value, currency: instrument.currency),
            valueColor: .primary,
            detail: String(localized: "\(AssetUnitsFormat.quantity(summary.quantity)) quote"),
            accessibilityLabel: accessibilityText
        ) {
            AssetIcon(kind: instrument.kind)
        }
    }

    /// "Vanguard FTSE All-World · 112,40 € al 5 dic", o "Prezzo da inserire".
    private var subtitle: String {
        let instrument = summary.instrument
        let price = summary.currentPrice.map { price in
            String(localized: "\(AssetUnitsFormat.price(price.price, currency: instrument.currency)) al \(DayFormat.long(price.date))")
        } ?? String(localized: "Prezzo da inserire")
        return instrument.symbol == nil ? price : "\(instrument.name) · \(price)"
    }

    private var accessibilityText: String {
        let instrument = summary.instrument
        return [
            String(localized: instrument.kind.title),
            instrument.shortName,
            String(localized: "\(AssetUnitsFormat.quantity(summary.quantity)) quote"),
            MoneyFormat.string(minorUnits: summary.value, currency: instrument.currency),
            subtitle,
        ].joined(separator: ", ")
    }
}

// MARK: Dettaglio

/// Uno strumento: valore e profitto complessivi, prezzo, posizioni nei conti e storico dei prezzi.
struct InstrumentDetailView: View {
    @State private var model: InstrumentDetailModel
    @State private var isConfirmingArchive = false
    @State private var isConfirmingRemoval = false
    @State private var actionFailed = false
    @Environment(AppRouter.self) private var router
    private let onRemoved: () -> Void

    init(instrumentID: InstrumentID, instruments: any InstrumentRepository, onRemoved: @escaping () -> Void) {
        _model = State(initialValue: InstrumentDetailModel(instrumentID: instrumentID, instruments: instruments))
        self.onRemoved = onRemoved
    }

    var body: some View {
        Group {
            if let summary = model.summary {
                details(summary)
                    .appListStyle()
            } else if model.isMissing {
                ContentUnavailableView("Strumento non disponibile", systemImage: "exclamationmark.triangle")
            } else if model.loadFailed {
                ContentUnavailableView(
                    "Dati non disponibili",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Non è stato possibile caricare lo strumento.")
                )
            } else {
                ProgressView()
            }
        }
        .navigationTitle(model.summary?.instrument.shortName ?? String(localized: "Strumento"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if let summary = model.summary {
                toolbar(summary)
            }
        }
        .alert("Operazione non riuscita", isPresented: $actionFailed) {
            Button("OK", role: .cancel) {}
        }
        .task { await model.observeSummary() }
        .task { await model.observePositions() }
        .task { await model.observePrices() }
    }

    @ToolbarContentBuilder
    private func toolbar(_ summary: InstrumentSummary) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu("Altro", systemImage: "ellipsis") {
                Button("Modifica", systemImage: "pencil") { router.editor = .editInstrument(model.instrumentID) }
                if summary.instrument.isArchived {
                    Button("Ripristina", systemImage: "tray.and.arrow.up") { setArchived(false) }
                } else {
                    Button("Archivia", systemImage: "archivebox") {
                        if model.archivingNeedsConfirmation {
                            isConfirmingArchive = true
                        } else {
                            setArchived(true)
                        }
                    }
                }
                if model.canDelete {
                    Button("Elimina", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
                }
            }
            .confirmationDialog(
                "Archiviare uno strumento che possiedi?",
                isPresented: $isConfirmingArchive,
                titleVisibility: .visible
            ) {
                Button("Archivia") { setArchived(true) }
            } message: {
                Text("Non lo vedrai tra quelli da comprare, ma le sue quote restano nei conti e nel patrimonio.")
            }
            .confirmationDialog("Eliminare questo strumento?", isPresented: $isConfirmingRemoval, titleVisibility: .visible) {
                Button("Elimina", role: .destructive, action: remove)
            } message: {
                Text("Se ne vanno anche i suoi prezzi.")
            }
        }
    }

    private func details(_ summary: InstrumentSummary) -> some View {
        let instrument = summary.instrument
        return List {
            Section {
                DetailHeader(
                    value: MoneyFormat.string(minorUnits: summary.value, currency: instrument.currency),
                    valueColor: .primary,
                    title: Text(verbatim: instrument.name)
                ) {
                    AssetIcon(kind: instrument.kind)
                } accessory: {
                    if let unrealized = summary.unrealized {
                        ProfitText(amount: unrealized, fraction: summary.unrealizedFraction, currency: instrument.currency)
                    } else if summary.isOpen {
                        Text("Prezzo da inserire: il valore è il costo di carico.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                if instrument.isArchived {
                    Label("Strumento archiviato", systemImage: "archivebox")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                LabeledContent("Prezzo attuale") {
                    if let price = summary.currentPrice {
                        VStack(alignment: .trailing) {
                            Text(verbatim: AssetUnitsFormat.price(price.price, currency: instrument.currency))
                            Text("al \(DayFormat.long(price.date))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Da inserire")
                            .foregroundStyle(.secondary)
                    }
                }
                Button("Aggiorna prezzo", systemImage: "arrow.clockwise") {
                    router.editor = .updateInstrumentPrice(model.instrumentID)
                }
                LabeledContent("Quote su tutti i conti", value: AssetUnitsFormat.quantity(summary.quantity))
                LabeledContent("Costo di carico", value: MoneyFormat.string(minorUnits: summary.costBasisMinorUnits, currency: instrument.currency))
                if let symbol = instrument.symbol {
                    LabeledContent("Simbolo", value: symbol)
                }
                LabeledContent("Tipo") { Text(instrument.kind.title) }
            } footer: {
                Text("Il prezzo vale per tutti i conti che hanno questo strumento.")
            }

            if !model.positions.isEmpty {
                Section("Nei conti") {
                    ForEach(model.positions) { holding in
                        AccountsRouteRow(route: .asset(holding.id), isSelectable: false) {
                            InstrumentPositionRow(holding: holding)
                        }
                    }
                }
            }

            if !model.prices.isEmpty {
                Section {
                    ForEach(model.prices, id: \.date) { price in
                        priceRow(price, currency: instrument.currency)
                    }
                } header: {
                    Text("Prezzi")
                } footer: {
                    Text("I prezzi inseriti a mano si possono togliere; quelli degli acquisti e delle vendite seguono i movimenti.")
                }
            }
        }
    }

    @ViewBuilder
    private func priceRow(_ price: InstrumentPrice, currency: String) -> some View {
        let row = LabeledContent {
            Text(verbatim: AssetUnitsFormat.price(price.price, currency: currency))
                .monospacedDigit()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(DayFormat.long(price.date))
                Text(price.source == .manual ? "Inserito a mano" : "Da un acquisto o una vendita")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        if price.source == .manual {
            row
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Togli", systemImage: "trash", role: .destructive) { deletePrice(price) }
                }
                .contextMenu {
                    Button("Togli il prezzo", systemImage: "trash", role: .destructive) { deletePrice(price) }
                }
        } else {
            row
        }
    }

    private func setArchived(_ isArchived: Bool) {
        Task {
            do {
                try await model.setArchived(isArchived)
            } catch {
                actionFailed = true
            }
        }
    }

    private func remove() {
        Task {
            do {
                if try await model.remove() == .deleted {
                    onRemoved()
                }
            } catch {
                actionFailed = true
            }
        }
    }

    private func deletePrice(_ price: InstrumentPrice) {
        Task {
            do {
                try await model.deletePrice(price)
            } catch {
                actionFailed = true
            }
        }
    }
}

/// La posizione di uno strumento in un conto: il conto, le quote e il prezzo medio, il valore e il profitto.
struct InstrumentPositionRow: View {
    let holding: AssetHolding

    var body: some View {
        let asset = holding.asset
        let position = holding.position
        MovementRowLayout(
            title: holding.accountName,
            subtitle: subtitle,
            value: MoneyFormat.string(minorUnits: holding.value, currency: asset.currency),
            valueColor: .primary,
            detail: holding.unrealized.map { MoneyFormat.string(minorUnits: $0, currency: asset.currency, signed: $0 != 0) },
            accessibilityLabel: "\(holding.accountName), \(subtitle), \(MoneyFormat.string(minorUnits: holding.value, currency: asset.currency))"
        ) {
            CircleIcon(symbol: "building.columns", color: .secondary)
        }
        .opacity(position.isOpen ? 1 : 0.6)
    }

    /// "8 quote · PMC 100,00 €", o "Chiusa" senza quote.
    private var subtitle: String {
        let position = holding.position
        guard position.isOpen, let averageCost = position.averageCost else { return String(localized: "Chiusa") }
        let cost = averageCost.formatted(.currency(code: holding.asset.currency).precision(.fractionLength(2...AssetUnits.fractionDigits)))
        return String(localized: "\(AssetUnitsFormat.quantity(position.quantity)) quote · PMC \(cost)")
    }
}
