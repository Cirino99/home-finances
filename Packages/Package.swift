// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "HomeFinancesKit",
    defaultLocalization: "it",
    platforms: [
        .iOS(.v27),
        .macOS(.v27),
    ],
    products: [
        .library(
            name: "HomeFinancesKit",
            targets: [
                "Core",
                "Persistence",
                "AppSecurity",
                "DesignSystem",
                "LockFeature",
                "HomeFeature",
                "HistoryFeature",
                "AccountsFeature",
                "OperationEditorFeature",
                "SettingsFeature",
            ]
        ),
    ],
    dependencies: [
        // GRDB collegato a SQLCipher invece che al SQLite di sistema (§ 5.7): fork ufficiale mantenuto
        // dal team di SQLCipher con l'approvazione dell'autore di GRDB. SQLCipher arriva dal pacchetto
        // ufficiale di Zetetic, dipendenza del fork. Versione esatta: gli aggiornamenti si decidono (piano, § 3.1).
        .package(url: "https://github.com/sqlcipher/GRDB.swift.git", exact: "7.12.0"),
    ],
    targets: [
        // Modelli di dominio e regole: nessuna dipendenza.
        .target(name: "Core", path: "Core"),

        // Unico modulo che conosce GRDB e il percorso del database (§ 5.6).
        .target(
            name: "Persistence",
            dependencies: [
                "Core",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            path: "Persistence"
        ),

        // "Security" collide con il framework di sistema: il modulo si chiama AppSecurity.
        .target(name: "AppSecurity", dependencies: ["Core"], path: "Security"),

        .target(name: "DesignSystem", dependencies: ["Core"], path: "DesignSystem"),

        // Le feature dipendono da Core, DesignSystem e dai protocolli dei repository, mai da GRDB.
        .target(name: "LockFeature", dependencies: ["Core", "DesignSystem", "AppSecurity"], path: "Features/Lock"),
        .target(name: "HomeFeature", dependencies: ["Core", "DesignSystem", "OperationEditorFeature"], path: "Features/Home"),
        .target(name: "HistoryFeature", dependencies: ["Core", "DesignSystem", "OperationEditorFeature"], path: "Features/History"),
        .target(name: "AccountsFeature", dependencies: ["Core", "DesignSystem", "OperationEditorFeature"], path: "Features/Accounts"),
        .target(name: "OperationEditorFeature", dependencies: ["Core", "DesignSystem"], path: "Features/OperationEditor"),
        .target(
            name: "SettingsFeature",
            dependencies: ["Core", "DesignSystem", "AppSecurity", "OperationEditorFeature"],
            path: "Features/Settings"
        ),

        .testTarget(name: "CoreTests", dependencies: ["Core"], path: "Tests/CoreTests"),
        .testTarget(name: "PersistenceTests", dependencies: ["Core", "Persistence"], path: "Tests/PersistenceTests"),
        .testTarget(name: "AppSecurityTests", dependencies: ["AppSecurity"], path: "Tests/AppSecurityTests"),
        .testTarget(
            name: "OperationEditorFeatureTests",
            dependencies: ["Core", "OperationEditorFeature", "Persistence"],
            path: "Tests/OperationEditorFeatureTests"
        ),
        .testTarget(
            name: "HomeFeatureTests",
            dependencies: ["Core", "HomeFeature", "Persistence"],
            path: "Tests/HomeFeatureTests"
        ),
        .testTarget(
            name: "HistoryFeatureTests",
            dependencies: ["Core", "DesignSystem", "HistoryFeature", "Persistence"],
            path: "Tests/HistoryFeatureTests"
        ),
        .testTarget(
            name: "AccountsFeatureTests",
            dependencies: ["Core", "DesignSystem", "AccountsFeature", "Persistence"],
            path: "Tests/AccountsFeatureTests"
        ),
    ]
)
