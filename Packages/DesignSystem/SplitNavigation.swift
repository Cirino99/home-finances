import SwiftUI

/// Elenco e dettaglio delle sezioni con un percorso, come Storico e Conti (§ 7.3), su iPhone e iPad.
///
/// `path` è l'unica fonte del percorso: su iPhone è lo stack; su iPad il primo elemento è la riga selezionata
/// nell'elenco e il resto ciò che si apre nel dettaglio. Il Mac ha la sua finestra a colonne (MIGLIORIE-GRAFICHE
/// M1, M2): lì, se qualcosa la usa ancora, è un solo stack come su iPhone.
public struct SplitNavigation<Route: Hashable, Root: View, Destination: View>: View {
    @Binding private var path: [Route]
    private let placeholder: LocalizedStringKey
    private let placeholderSymbol: String
    private let root: (Binding<Route?>?) -> Root
    private let destination: (Route) -> Destination
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    /// - Parameter root: l'elenco; riceve la selezione nelle colonne affiancate, `nil` nello stack.
    public init(
        path: Binding<[Route]>,
        placeholder: LocalizedStringKey,
        placeholderSymbol: String,
        @ViewBuilder root: @escaping (Binding<Route?>?) -> Root,
        @ViewBuilder destination: @escaping (Route) -> Destination
    ) {
        _path = path
        self.placeholder = placeholder
        self.placeholderSymbol = placeholderSymbol
        self.root = root
        self.destination = destination
    }

    public var body: some View {
        #if os(iOS)
        if horizontalSizeClass == .regular {
            NavigationSplitView {
                root(selection)
                    .navigationSplitViewColumnWidth(min: 320, ideal: 380, max: 480)
            } detail: {
                detail
            }
        } else {
            stack
        }
        #else
        stack
        #endif
    }

    private var stack: some View {
        NavigationStack(path: $path) {
            root(nil)
                .navigationDestination(for: Route.self, destination: destination)
        }
    }

    private var selection: Binding<Route?> {
        Binding(
            get: { path.first },
            set: { route in path = route.map { [$0] } ?? [] }
        )
    }

    /// Ciò che si è aperto dentro il dettaglio, oltre alla selezione.
    private var detailPath: Binding<[Route]> {
        Binding(
            get: { Array(path.dropFirst()) },
            set: { newPath in
                if let first = path.first {
                    path = [first] + newPath
                }
            }
        )
    }

    @ViewBuilder
    private var detail: some View {
        if let route = path.first {
            NavigationStack(path: detailPath) {
                destination(route)
                    .navigationDestination(for: Route.self, destination: destination)
            }
            .id(route)
        } else {
            ContentUnavailableView(placeholder, systemImage: placeholderSymbol)
        }
    }
}

/// Elenco con selezione nella colonna di una split view, senza selezione in uno stack.
public struct SelectableList<Route: Hashable, Content: View>: View {
    private let selection: Binding<Route?>?
    private let content: Content

    public init(selection: Binding<Route?>?, @ViewBuilder content: () -> Content) {
        self.selection = selection
        self.content = content()
    }

    public var body: some View {
        if let selection {
            List(selection: selection) { content }
                .splitListStyle()
                .environment(\.defaultMinListRowHeight, 52)
        } else {
            List { content }
                .splitListStyle()
                .environment(\.defaultMinListRowHeight, 52)
        }
    }
}

/// Riga che apre `route`: nella colonna con selezione basta il tag. Altrove, su iPhone e iPad è un
/// link dello stack; su Mac il dettaglio non ha uno stack, quindi `open` aggiunge `route` al percorso.
public struct RouteRow<Route: Hashable, Content: View>: View {
    private let route: Route
    private let isSelectable: Bool
    private let open: (Route) -> Void
    private let content: Content

    public init(route: Route, isSelectable: Bool, open: @escaping (Route) -> Void, @ViewBuilder content: () -> Content) {
        self.route = route
        self.isSelectable = isSelectable
        self.open = open
        self.content = content()
    }

    public var body: some View {
        if isSelectable {
            content.tag(route)
        } else {
            #if os(macOS)
            Button {
                open(route)
            } label: {
                HStack {
                    content
                    Image(systemName: "chevron.right")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            #else
            NavigationLink(value: route) { content }
            #endif
        }
    }
}
