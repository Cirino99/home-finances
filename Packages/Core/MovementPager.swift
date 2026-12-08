import Foundation
import Observation

/// Movimenti a pagine con filtri e ricerca, per lo Storico (§ 8.3) e per i movimenti di un conto
/// (MIGLIORIE-GRAFICHE C1). Chi lo usa imposta `filter`; il pager decide quante righe leggere e
/// riparte dalla prima pagina quando i filtri cambiano.
@MainActor
@Observable
public final class MovementPager {
    /// Periodo, ricerca, tipo, categoria e conto. `limit` e `offset` li decide il pager.
    public var filter: MovementQuery {
        didSet {
            if filter != oldValue { pages = 1 }
        }
    }

    public private(set) var items: [MovementListItem] = []
    public private(set) var hasLoaded = false
    public private(set) var loadFailed = false

    private var pages = 1
    private let pageSize: Int
    /// Quanto aspettare dall'ultima lettera prima di cercare (ANALISI-DB § 4.1): la ricerca scorre tutti
    /// i movimenti, e ripeterla a ogni lettera si sentirebbe su un iPhone meno recente.
    private let searchDelay: Duration
    /// Il testo dell'ultima ricerca eseguita: cambiare filtri o pagine con lo stesso testo non fa aspettare.
    private var searchedText = ""
    private let movements: any MovementRepository

    public init(
        filter: MovementQuery = MovementQuery(),
        movements: any MovementRepository,
        pageSize: Int = MovementQuery.defaultPageSize,
        searchDelay: Duration = .milliseconds(300)
    ) {
        self.filter = filter
        self.movements = movements
        self.pageSize = pageSize
        self.searchDelay = searchDelay
    }

    /// La lettura da fare: i filtri con tante righe quante sono le pagine chieste. Chi mostra i movimenti
    /// riavvia `observe()` quando cambia.
    public var query: MovementQuery {
        var query = filter
        query.limit = pageSize * pages
        query.offset = 0
        return query
    }

    /// Una pagina piena può averne un'altra dopo; una incompleta è l'ultima.
    public var hasMore: Bool {
        items.count >= query.limit
    }

    public func loadMore() {
        if hasMore {
            pages += 1
        }
    }

    public func observe() async {
        let text = (filter.searchText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, text != searchedText {
            // Una lettera nuova cambia `query`: chi mostra l'elenco riavvia questa lettura, e l'attesa si interrompe.
            do {
                try await Task.sleep(for: searchDelay)
            } catch {
                return
            }
        }
        searchedText = text
        do {
            for try await value in movements.observeMovements(query) {
                items = value
                hasLoaded = true
            }
        } catch {
            loadFailed = true
        }
    }
}

/// Movimenti consecutivi con la stessa chiave: lo stesso giorno nello Storico, lo stesso mese nei movimenti
/// di un conto.
public struct MovementSection<Key: Hashable & Sendable>: Identifiable, Equatable, Sendable {
    public let key: Key
    public let items: [MovementListItem]

    public var id: Key { key }
}

public extension Array where Element == MovementListItem {
    /// Raggruppa nell'ordine in cui arrivano i movimenti, dal più recente: una sezione per chiave consecutiva.
    func sections<Key: Hashable & Sendable>(by key: (MovementListItem) -> Key) -> [MovementSection<Key>] {
        var sections: [MovementSection<Key>] = []
        var current: [MovementListItem] = []
        var currentKey: Key?
        for item in self {
            let itemKey = key(item)
            if let currentKey, currentKey != itemKey {
                sections.append(MovementSection(key: currentKey, items: current))
                current = []
            }
            currentKey = itemKey
            current.append(item)
        }
        if let currentKey {
            sections.append(MovementSection(key: currentKey, items: current))
        }
        return sections
    }
}
