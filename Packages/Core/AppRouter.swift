import Foundation
import Observation

/// Sezioni dell'app, nell'ordine dei tab: Home · Storico · Conti (§ 7.1).
public enum AppTab: String, CaseIterable, Sendable {
    case home
    case history
    case accounts
}

/// Cosa deve mostrare l'editor (§ 7.3). `nil` nel router significa editor chiuso.
public enum EditorRequest: Hashable, Identifiable, Sendable {
    /// `kind` è già impostato dall'aggiunta rapida, altrimenti `nil`.
    case new(kind: OperationKind?)
    case edit(OperationID)
    /// Nuovo trasferimento (§ 8.8); `from` è il conto da cui si è partiti, altrimenti `nil`.
    case newTransfer(from: AccountID?)
    case editTransfer(TransferID)
    /// Acquisto, vendita o asset già posseduto in un conto (§ 8.9). `asset` è quello da cui si è partiti;
    /// senza, si sceglie tra gli asset del conto o se ne crea uno nuovo.
    case newTrade(kind: AssetTradeKind, account: AccountID, asset: AssetID?)
    case editTrade(AssetTradeID)
    /// "Trasferisci" dal dettaglio di un asset: quote verso un altro conto (PIANO-ASSET § 5).
    case newAssetTransfer(from: AssetID)
    case editAssetTransfer(AssetTransferID)
    /// Nuovo strumento dell'anagrafica, o nome, simbolo e tipo di uno esistente (PIANO-ANAGRAFICA-ASSET § 2.5).
    case newInstrument
    case editInstrument(InstrumentID)
    /// "Aggiorna prezzo" di uno strumento: vale per tutti i conti che lo hanno.
    case updateInstrumentPrice(InstrumentID)

    public var id: Self { self }

    /// `true` per le richieste che aprono l'editor di trasferimento invece di quello di operazione.
    public var isTransfer: Bool {
        switch self {
        case .newTransfer, .editTransfer: true
        case .new, .edit, .newTrade, .editTrade, .newAssetTransfer, .editAssetTransfer,
             .newInstrument, .editInstrument, .updateInstrumentPrice:
            false
        }
    }

    /// `true` per le richieste che riguardano gli asset.
    public var isAsset: Bool {
        switch self {
        case .newTrade, .editTrade, .newAssetTransfer, .editAssetTransfer,
             .newInstrument, .editInstrument, .updateInstrumentPrice:
            true
        case .new, .edit, .newTransfer, .editTransfer: false
        }
    }
}

/// Segmenti dello Storico (§ 8.3).
public enum HistorySegment: String, CaseIterable, Sendable {
    case operations
    case months
    case years
    /// Statistiche per categoria come quarta vista (MIGLIORIE-GRAFICHE S1).
    case statistics
}

public enum HistoryRoute: Hashable, Sendable {
    case operation(OperationID)
    case transfer(TransferID)
    case assetTrade(AssetTradeID)
    case assetTransfer(AssetTransferID)
    case month(YearMonth)
    case year(Int)
    /// Entrate e uscite per categoria (§ 8.10); il periodo è quello di partenza, poi si cambia nella vista.
    case statistics(StatisticsPeriod)
    /// I movimenti di una categoria in un mese o in un anno, da una riga delle Statistiche (MIGLIORIE-GRAFICHE S3).
    case category(CategoryID, StatisticsPeriod)
    /// Gli acquisti (`buy`) o le vendite (`sell`) di asset di un periodo, dalle righe "Acquisti di asset" e
    /// "Vendite di asset" delle Statistiche con gli investimenti inclusi.
    case assetTrades(AssetTradeKind, StatisticsPeriod)
}

/// Dettagli aperti dalla Home (§ 8.2): le ultime operazioni comprendono trasferimenti, acquisti e vendite.
public enum HomeRoute: Hashable, Sendable {
    case operation(OperationID)
    case transfer(TransferID)
    case assetTrade(AssetTradeID)
    case assetTransfer(AssetTransferID)
}

/// Percorso del tab Conti (§ 8.7): un conto, e da lì i suoi movimenti, un suo movimento o un suo asset (§ 8.9);
/// oppure l'anagrafica degli strumenti, e da lì uno strumento (PIANO-ANAGRAFICA-ASSET § 2.5).
public enum AccountsRoute: Hashable, Sendable {
    case account(AccountID)
    /// Tutti i movimenti di un conto, con il filtro scelto nel dettaglio (MIGLIORIE-GRAFICHE C1).
    case movements(AccountID, MovementKind?)
    case instruments
    case instrument(InstrumentID)
    case operation(OperationID)
    case transfer(TransferID)
    case asset(AssetID)
    case assetTrade(AssetTradeID)
    case assetTransfer(AssetTransferID)
}

/// Modifica o rimozione di un conto chieste fuori da Gestisci conti (MIGLIORIE-GRAFICHE M5): l'inspector del conto,
/// il menu Conto e la sidebar del Mac. Le esegue la radice dell'app, con lo stesso foglio e lo stesso avviso.
public enum AccountAction: Hashable, Sendable, Identifiable {
    case edit(AccountID)
    case remove(AccountID)

    public var id: Self { self }
}

/// Azioni sui dati chieste dalle Impostazioni o dal menu del Mac (§ 10). Le esegue la radice dell'app:
/// un pannello non si può aprire mentre si sta chiudendo lo sheet delle Impostazioni.
public enum DataTransferRequest: Equatable, Sendable {
    case exportDatabase
    case importDatabase
    case exportCSV
    /// Report CSV di un periodo, dalle Statistiche (§ 8.10, § 10.5). Con `includesInvestments` falso acquisti e
    /// vendite di asset restano fuori dalle categorie, come nelle Statistiche (MIGLIORIE-GRAFICHE S4).
    case exportReport(StatisticsPeriod, includesInvestments: Bool)
    /// CSV dei movimenti selezionati nella tabella del Mac (MIGLIORIE-GRAFICHE M2), con le colonne dell'export completo.
    case exportMovements([MovementListItem])
    case undoImport
}

/// Stato della navigazione. Ogni punto dell'app apre l'editor impostando `editor`:
/// lo sheet è presentato una sola volta, dalla radice (§ 7.3).
@MainActor
@Observable
public final class AppRouter {
    public var selectedTab: AppTab = .home
    public var editor: EditorRequest?
    /// Dettagli aperti dalla Home (§ 8.2).
    public var homePath: [HomeRoute] = []
    /// Cambiando segmento il percorso si svuota: le righe di un altro segmento non possono restare selezionate.
    /// Qui e non nella vista: chi cambia segmento e percorso insieme, come `showCategory`, li ritrova come li ha
    /// lasciati, invece di vedersi svuotare il percorso dopo.
    public var historySegment: HistorySegment = .operations {
        didSet {
            if historySegment != oldValue { historyPath = [] }
        }
    }
    public var historyPath: [HistoryRoute] = []
    /// Periodo chiesto alle Statistiche dello Storico da fuori, per esempio da "Tutte" in Home (G2).
    /// Le Statistiche lo leggono, lo applicano e lo azzerano.
    public var pendingStatisticsPeriod: StatisticsPeriod?
    /// Mese chiesto ai Movimenti del Mac da fuori: il doppio clic su un mese nelle Statistiche (MIGLIORIE-GRAFICHE M6).
    /// I Movimenti lo leggono, lo applicano e lo azzerano.
    public var pendingMovementsMonth: YearMonth?
    /// Come `historyPath`: su iPad e Mac il primo elemento è il conto selezionato.
    public var accountsPath: [AccountsRoute] = []
    public var isSettingsPresented = false
    /// Vedi `AccountAction`.
    public var accountAction: AccountAction?
    /// "Gestisci conti" dal tab Conti (§ 8.7): la stessa schermata delle Impostazioni.
    public var isAccountManagementPresented = false
    public var dataTransferRequest: DataTransferRequest?
    /// File `.homefinances` aperto dall'esterno: l'import parte solo dopo lo sblocco (§ 10.4).
    public var pendingImportURL: URL?
    /// Esito di un'azione sui dati, mostrato sopra tutto.
    public var transferMessage: String?
    /// ⌘F: il campo di ricerca prende il focus appena è sullo schermo.
    public var isSearchPending = false
    /// Il patrimonio in fondo alla sidebar del Mac: il Riepilogo scorre fino al suo riquadro (MIGLIORIE-GRAFICHE C2).
    /// Il Riepilogo lo legge, scorre e lo azzera.
    public var isNetWorthPending = false

    public init() {}

    /// La ricerca sta nel segmento Operazioni dello Storico (§ 8.3).
    public func requestSearch() {
        selectedTab = .history
        historySegment = .operations
        isSearchPending = true
    }

    public func newOperation(kind: OperationKind? = nil) {
        editor = .new(kind: kind)
    }

    /// "Trasferisci" (§ 7.2): `from` è il conto aperto, se c'è.
    public func newTransfer(from account: AccountID? = nil) {
        editor = .newTransfer(from: account)
    }

    /// "Compra", "Vendi", "Aggiungi asset posseduto" (§ 8.9).
    public func newTrade(_ kind: AssetTradeKind, account: AccountID, asset: AssetID? = nil) {
        editor = .newTrade(kind: kind, account: account, asset: asset)
    }

    /// "Vedi tutti" in Home (§ 7.3).
    public func showAllOperations() {
        selectedTab = .history
        historySegment = .operations
        historyPath = []
    }

    /// "Tutte" sotto le spese per categoria in Home (MIGLIORIE-GRAFICHE G2): le Statistiche dello Storico
    /// sul mese che la Home sta mostrando.
    public func showStatistics(_ period: StatisticsPeriod) {
        selectedTab = .history
        historySegment = .statistics
        historyPath = []
        pendingStatisticsPeriod = period
    }

    /// Una categoria delle spese in Home (G2): le Statistiche dello stesso mese e sopra i movimenti della categoria.
    /// Sempre lì, qualunque fosse l'ultima vista dello Storico; "Indietro" riporta alle Statistiche, come da una riga
    /// delle Statistiche stesse.
    public func showCategory(_ category: CategoryID, in period: StatisticsPeriod) {
        selectedTab = .history
        historySegment = .statistics
        pendingStatisticsPeriod = period
        historyPath = [.category(category, period)]
    }

    /// Un mese della vista Anno delle Statistiche del Mac (M6): i Movimenti di quel mese, senza ricerca.
    public func showMovements(in month: YearMonth) {
        selectedTab = .history
        historySegment = .operations
        historyPath = []
        pendingMovementsMonth = month
    }

    /// Il riquadro Patrimonio del Riepilogo del Mac (C2).
    public func showNetWorth() {
        selectedTab = .home
        homePath = []
        isNetWorthPending = true
    }

    /// Al blocco si chiude ciò che è aperto sopra il contenuto (§ 5.4). Tab e percorso restano,
    /// così dopo lo sblocco l'utente ritrova la stessa posizione.
    public func dismissPresentations() {
        editor = nil
        accountAction = nil
        isSettingsPresented = false
        isAccountManagementPresented = false
        dataTransferRequest = nil
    }

    /// Dopo un import i dati sono altri: niente di ciò che era aperto ha più senso (§ 10.4).
    public func resetNavigation() {
        dismissPresentations()
        selectedTab = .home
        homePath = []
        historyPath = []
        accountsPath = []
        pendingStatisticsPeriod = nil
        pendingMovementsMonth = nil
        isNetWorthPending = false
    }
}

// MARK: Route da un movimento

public extension HistoryRoute {
    /// Il dettaglio di un movimento dello Storico.
    init(_ movement: MovementID) {
        switch movement {
        case .operation(let id): self = .operation(id)
        case .transfer(let id): self = .transfer(id)
        case .assetTrade(let id): self = .assetTrade(id)
        case .assetTransfer(let id): self = .assetTransfer(id)
        }
    }
}

public extension AccountsRoute {
    /// Il dettaglio di un movimento di un conto.
    init(_ movement: MovementID) {
        switch movement {
        case .operation(let id): self = .operation(id)
        case .transfer(let id): self = .transfer(id)
        case .assetTrade(let id): self = .assetTrade(id)
        case .assetTransfer(let id): self = .assetTransfer(id)
        }
    }
}

public extension HomeRoute {
    /// Il dettaglio di uno degli ultimi movimenti.
    init(_ movement: MovementID) {
        switch movement {
        case .operation(let id): self = .operation(id)
        case .transfer(let id): self = .transfer(id)
        case .assetTrade(let id): self = .assetTrade(id)
        case .assetTransfer(let id): self = .assetTransfer(id)
        }
    }
}

public extension EditorRequest {
    /// L'editor giusto per modificare un movimento: di operazione, di trasferimento o di asset.
    init(editing movement: MovementID) {
        switch movement {
        case .operation(let id): self = .edit(id)
        case .transfer(let id): self = .editTransfer(id)
        case .assetTrade(let id): self = .editTrade(id)
        case .assetTransfer(let id): self = .editAssetTransfer(id)
        }
    }
}
