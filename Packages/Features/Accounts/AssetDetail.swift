import Core
import DesignSystem
import Foundation
import Observation
import SwiftUI

// MARK: Modello

/// Una riga tra i movimenti di un asset: acquisto, vendita, asset già posseduto o trasferimento.
enum AssetEntry: Identifiable, Equatable {
    case trade(AssetTradeListItem)
    case transfer(AssetTransferListItem)

    enum ID: Hashable {
        case trade(AssetTradeID)
        case transfer(AssetTransferID)
    }

    var id: ID {
        switch self {
        case .trade(let item): .trade(item.id)
        case .transfer(let item): .transfer(item.id)
        }
    }

    var date: Day {
        switch self {
        case .trade(let item): item.trade.date
        case .transfer(let item): item.transfer.date
        }
    }

    var createdAt: Date {
        switch self {
        case .trade(let item): item.trade.createdAt
        case .transfer(let item): item.transfer.createdAt
        }
    }
}

/// Un asset con la sua posizione e i suoi movimenti (§ 8.9). Si aggiorna da solo dopo ogni movimento.
@MainActor
@Observable
final class AssetDetailModel {
    let assetID: AssetID
    private(set) var holding: AssetHolding?
    private(set) var trades: [AssetTradeListItem] = []
    private(set) var transfers: [AssetTransferListItem] = []
    private(set) var hasLoaded = false
    private(set) var loadFailed = false

    /// Movimenti e trasferimenti insieme, dal più recente (PIANO-ASSET § 5.3).
    var entries: [AssetEntry] {
        (trades.map(AssetEntry.trade) + transfers.map(AssetEntry.transfer)).sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.createdAt > rhs.createdAt
        }
    }

    /// Con quote possedute si possono spostare su un altro conto; l'editor dice se non ce n'è uno.
    var canTransfer: Bool {
        canSell
    }

    private let assets: any AssetRepository

    init(assetID: AssetID, assets: any AssetRepository) {
        self.assetID = assetID
        self.assets = assets
    }

    var isMissing: Bool {
        hasLoaded && holding == nil
    }

    /// Su un asset archiviato non si compra; vendere quello che resta si può.
    var canBuy: Bool {
        holding.map { !$0.asset.isArchived } ?? false
    }

    var canSell: Bool {
        holding?.position.isOpen ?? false
    }

    /// Archiviare un asset ancora posseduto chiede conferma: il suo valore resta nel patrimonio (§ 8.9).
    var archivingNeedsConfirmation: Bool {
        holding.map { !$0.asset.isArchived && $0.position.isOpen } ?? false
    }

    /// Il realizzato si mostra solo se c'è stata almeno una vendita.
    var hasSales: Bool {
        trades.contains { $0.trade.kind == .sell }
    }

    func observeHolding() async {
        do {
            for try await value in assets.observeHolding(assetID) {
                holding = value
                hasLoaded = true
            }
        } catch {
            loadFailed = true
        }
    }

    func observeTrades() async {
        do {
            for try await value in assets.observeTrades(asset: assetID) {
                trades = value
            }
        } catch {
            loadFailed = true
        }
    }

    func observeTransfers() async {
        do {
            for try await value in assets.observeTransfers(asset: assetID) {
                transfers = value
            }
        } catch {
            loadFailed = true
        }
    }

    func setArchived(_ isArchived: Bool) async throws {
        try await assets.setArchived(assetID, isArchived: isArchived)
    }

    /// Cancella l'asset se non ha movimenti, altrimenti lo archivia.
    func remove() async throws -> RemovalOutcome {
        try await assets.remove(assetID)
    }
}

// MARK: Vista

/// Valore, profitto/perdita, prezzo medio e prezzo attuale, movimenti (§ 8.9).
struct AssetDetailView: View {
    @State private var model: AssetDetailModel
    @State private var isConfirmingArchive = false
    @State private var isConfirmingRemoval = false
    @State private var actionFailed = false
    @State private var pendingDeletion: MovementID?
    @State private var deleteError: String?
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    private let deleter: MovementDeleter
    private let onRemoved: () -> Void

    init(assetID: AssetID, repositories: AccountsRepositories, onRemoved: @escaping () -> Void) {
        _model = State(initialValue: AssetDetailModel(assetID: assetID, assets: repositories.assets))
        deleter = repositories.deleter
        self.onRemoved = onRemoved
    }

    var body: some View {
        Group {
            if let holding = model.holding {
                details(holding)
                    .appListStyle()
            } else if model.isMissing {
                ContentUnavailableView("Asset non disponibile", systemImage: "exclamationmark.triangle")
            } else if model.loadFailed {
                ContentUnavailableView(
                    "Dati non disponibili",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Non è stato possibile caricare l'asset.")
                )
            } else {
                ProgressView()
            }
        }
        .navigationTitle(model.holding?.asset.shortName ?? String(localized: "Asset"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if let holding = model.holding {
                toolbar(holding)
            }
        }
        .alert("Operazione non riuscita", isPresented: $actionFailed) {
            Button("OK", role: .cancel) {}
        }
        .movementDeletionAlert($deleteError)
        .task { await model.observeHolding() }
        .task { await model.observeTrades() }
        .task { await model.observeTransfers() }
    }

    @ToolbarContentBuilder
    private func toolbar(_ holding: AssetHolding) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu("Altro", systemImage: "ellipsis") {
                // Nome, simbolo e tipo sono dello strumento: valgono per tutti i conti (PIANO-ANAGRAFICA-ASSET § 2.6).
                Button("Modifica strumento", systemImage: "pencil") { router.editor = .editInstrument(holding.asset.instrumentID) }
                if holding.asset.isArchived {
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
                if model.entries.isEmpty {
                    Button("Elimina", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
                }
            }
            .confirmationDialog(
                "Archiviare un asset che possiedi?",
                isPresented: $isConfirmingArchive,
                titleVisibility: .visible
            ) {
                Button("Archivia") { setArchived(true) }
            } message: {
                Text("Non lo vedrai tra gli asset del conto, ma il suo valore resta nel patrimonio.")
            }
            .confirmationDialog("Eliminare questo asset?", isPresented: $isConfirmingRemoval, titleVisibility: .visible) {
                Button("Elimina", role: .destructive, action: remove)
            }
        }
    }

    /// Compra, Vendi e Trasferisci sotto la testata, non nella toolbar (PIANO-GRAFICA § 2.2): su iPhone
    /// in verticale quattro elementi non ci stavano. Solo le azioni possibili.
    @ViewBuilder
    private func actions(_ holding: AssetHolding) -> some View {
        let account = holding.asset.accountID
        if model.canBuy || model.canSell || model.canTransfer {
            Section {
                ActionButtonRow {
                    if model.canBuy {
                        ActionButton("Compra", systemImage: AssetTradeKind.buy.symbolName, iconColor: .investment) {
                            router.newTrade(.buy, account: account, asset: model.assetID)
                        }
                    }
                    if model.canSell {
                        ActionButton("Vendi", systemImage: AssetTradeKind.sell.symbolName, iconColor: .investment) {
                            router.newTrade(.sell, account: account, asset: model.assetID)
                        }
                    }
                    if model.canTransfer {
                        ActionButton("Trasferisci", systemImage: "arrow.left.arrow.right.square", iconColor: .investment) {
                            router.editor = .newAssetTransfer(from: model.assetID)
                        }
                    }
                }
            }
        }
    }

    private func details(_ holding: AssetHolding) -> some View {
        let asset = holding.asset
        let position = holding.position
        return List {
            Section {
                // Valore sopra, come gli altri dettagli (PIANO-GRAFICA § 2.3).
                DetailHeader(
                    value: MoneyFormat.string(minorUnits: holding.value, currency: asset.currency),
                    valueColor: .primary,
                    title: Text(verbatim: asset.name)
                ) {
                    AssetIcon(kind: asset.kind)
                } accessory: {
                    if let unrealized = holding.unrealized {
                        ProfitText(amount: unrealized, fraction: holding.unrealizedFraction, currency: asset.currency)
                    } else if position.isOpen {
                        Text("Prezzo da inserire: il valore è il costo di carico.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                if asset.isArchived {
                    Label("Asset archiviato", systemImage: "archivebox")
                        .foregroundStyle(.secondary)
                }
            }

            actions(holding)

            Section {
                LabeledContent("Quantità", value: AssetUnitsFormat.quantity(position.quantity))
                if let averageCost = position.averageCost {
                    LabeledContent("Prezzo medio di carico", value: averageCost.formatted(.currency(code: asset.currency).precision(.fractionLength(2...AssetUnits.fractionDigits))))
                    LabeledContent("Costo di carico", value: MoneyFormat.string(minorUnits: position.costBasisMinorUnits, currency: asset.currency))
                }
                LabeledContent("Prezzo attuale") {
                    if let price = asset.currentPrice {
                        VStack(alignment: .trailing) {
                            Text(verbatim: AssetUnitsFormat.price(price, currency: asset.currency))
                            if let date = asset.currentPriceDate {
                                Text("al \(DayFormat.long(date))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text("Da inserire")
                            .foregroundStyle(.secondary)
                    }
                }
                Button("Aggiorna prezzo", systemImage: "arrow.clockwise") {
                    router.editor = .updateInstrumentPrice(asset.instrumentID)
                }
                if model.hasSales {
                    LabeledContent("Realizzato") {
                        ProfitText(amount: position.realizedMinorUnits, fraction: nil, currency: asset.currency)
                    }
                }
                if let symbol = asset.symbol {
                    LabeledContent("Simbolo", value: symbol)
                }
                LabeledContent("Tipo") { Text(asset.kind.title) }
                LabeledContent("Conto", value: holding.accountName)
                AccountsRouteRow(route: .instrument(asset.instrumentID), isSelectable: false) {
                    Text("Lo strumento in tutti i conti")
                }
            } footer: {
                Text("Il prezzo vale per tutti i conti con \(asset.shortName).")
            }

            Section("Movimenti") {
                ForEach(model.entries) { entry in
                    switch entry {
                    case .trade(let item):
                        AccountsRouteRow(route: .assetTrade(item.id), isSelectable: false) {
                            AssetTradeRow(item: item)
                        }
                        .movementActions(.assetTrade(item.id), pendingDeletion: $pendingDeletion) {
                            deleteEntry(.assetTrade(item.id))
                        }
                    case .transfer(let item):
                        AccountsRouteRow(route: .assetTransfer(item.id), isSelectable: false) {
                            AssetTransferRow(item: item, asset: model.assetID)
                        }
                        .movementActions(.assetTransfer(item.id), pendingDeletion: $pendingDeletion) {
                            deleteEntry(.assetTransfer(item.id))
                        }
                    }
                }
            }
        }
    }

    /// Come negli altri elenchi dei movimenti (PIANO-GRAFICA § 2.5).
    private func deleteEntry(_ id: MovementID) {
        deleteMovement(id, deleter: deleter, router: router) { deleteError = $0 }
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
}

// MARK: Righe

/// Un asset negli elenchi di un conto: valore e profitto/perdita (§ 8.9).
struct AssetHoldingRow: View {
    let holding: AssetHolding
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let asset = holding.asset
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            AssetIcon(kind: asset.kind)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: asset.symbol ?? asset.name)
                    .lineLimit(1)
                Text(verbatim: subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(isLarge ? nil : 1)
            }
            if !isLarge {
                Spacer()
            }
            VStack(alignment: isLarge ? .leading : .trailing, spacing: 2) {
                Text(MoneyFormat.string(minorUnits: holding.value, currency: asset.currency))
                    .monospacedDigit()
                if let unrealized = holding.unrealized {
                    ProfitText(amount: unrealized, fraction: holding.unrealizedFraction, currency: asset.currency)
                        .font(.footnote)
                } else if holding.position.isOpen {
                    Text("Prezzo da inserire")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Chiuso")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    /// Con il simbolo: "Vanguard FTSE All-World · 12 quote"; senza, solo le quote.
    private var subtitle: String {
        let quantity = String(localized: "\(AssetUnitsFormat.quantity(holding.position.quantity)) quote")
        return holding.asset.symbol == nil ? quantity : "\(holding.asset.name) · \(quantity)"
    }

    /// "ETF, VWCE, 12 quote, 1.320 euro, in profitto del 6,4 %" (§ 8.9).
    private var accessibilityText: String {
        let asset = holding.asset
        var parts = [
            String(localized: asset.kind.title),
            asset.symbol ?? asset.name,
            String(localized: "\(AssetUnitsFormat.quantity(holding.position.quantity)) quote"),
            MoneyFormat.string(minorUnits: holding.value, currency: asset.currency),
        ]
        if let fraction = holding.unrealizedFraction {
            let percent = abs(fraction).formatted(.percent.precision(.fractionLength(1)))
            parts.append(fraction >= 0 ? String(localized: "in profitto del \(percent)") : String(localized: "in perdita del \(percent)"))
        } else if !holding.hasPrice, holding.position.isOpen {
            parts.append(String(localized: "prezzo da inserire"))
        }
        return parts.joined(separator: ", ")
    }
}

/// Un trasferimento tra i movimenti di un asset, visto da quell'asset: "Trasferito a Wallet" se le quote
/// escono, "Ricevuto da Broker" se entrano, con la quantità al posto dell'importo (PIANO-ASSET § 5.3).
struct AssetTransferRow: View {
    let item: AssetTransferListItem
    let asset: AssetID

    var body: some View {
        let isOutgoing = item.transfer.fromAssetID == asset
        MovementRowLayout(
            title: title(isOutgoing: isOutgoing),
            subtitle: date,
            value: "\(isOutgoing ? "−" : "+")\(quantityText)",
            valueColor: .investment,
            // Il segno "−" letto da solo non dice nulla: a voce la direzione è nel titolo.
            accessibilityLabel: "\(title(isOutgoing: isOutgoing)), \(quantityText), \(date)"
        ) {
            AssetTransferIcon()
        }
    }

    private var date: String {
        DayFormat.long(item.transfer.date)
    }

    private var quantityText: String {
        String(localized: "\(AssetUnitsFormat.quantity(item.transfer.quantity)) quote")
    }

    private func title(isOutgoing: Bool) -> String {
        isOutgoing
            ? String(localized: "Trasferito a \(item.toAccountName)")
            : String(localized: "Ricevuto da \(item.fromAccountName)")
    }
}

/// Un movimento tra quelli di un asset: tipo, data, quantità e importo con il segno della liquidità.
struct AssetTradeRow: View {
    let item: AssetTradeListItem

    var body: some View {
        MovementRowLayout(
            title: title,
            subtitle: subtitle,
            value: amountText,
            // Un asset già posseduto non ha mosso liquidità: importo in secondo piano.
            valueColor: item.trade.kind == .opening ? .secondary : .investment,
            accessibilityLabel: "\(title), \(subtitle), \(amountText)"
        ) {
            AssetTradeIcon(kind: item.trade.kind)
        }
    }

    private var title: String {
        String(localized: item.trade.kind.title)
    }

    /// "12 ott 2026 · 4 quote".
    private var subtitle: String {
        let trade = item.trade
        return "\(DayFormat.long(trade.date)) · \(String(localized: "\(AssetUnitsFormat.quantity(trade.quantity)) quote"))"
    }

    /// "−" per l'acquisto e "+" per la vendita; un asset già posseduto non ha segno.
    private var amountText: String {
        let trade = item.trade
        return trade.kind == .opening
            ? MoneyFormat.string(minorUnits: trade.amount, currency: item.asset.currency)
            : MoneyFormat.string(minorUnits: item.signedAmount, currency: item.asset.currency, signed: true)
    }
}
