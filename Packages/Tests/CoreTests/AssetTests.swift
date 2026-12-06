import Foundation
import Testing
@testable import Core

/// Quantità e prezzi a 8 decimali (§ 6.1).
struct AssetUnitsTests {
    @Test(arguments: [
        ("12", 1_200_000_000),
        ("0,5", 50_000_000),
        ("0.00000001", 1),
        ("1234,12345678", 123_412_345_678),
    ] as [(String, Int64)])
    func parsesUpToEightDecimals(text: String, units: Int64) {
        #expect(AssetUnitsInput.units(from: text) == units)
    }

    @Test(arguments: ["", "0,000000001", "1.234,5", "-1", "1e3", "abc", "1,2,3"])
    func rejectsInvalidText(text: String) {
        #expect(AssetUnitsInput.units(from: text) == nil)
    }

    @Test func textHasNoUselessZeros() {
        let locale = Locale(identifier: "it_IT")
        #expect(AssetUnitsInput.text(units: 1_250_000_000, locale: locale) == "12,5")
        #expect(AssetUnitsInput.text(units: 12_345, locale: locale) == "0,00012345")
        #expect(AssetUnitsInput.text(units: 100_000_000, locale: locale) == "1")
    }

    @Test func amountInputStillAcceptsTwoDecimalsOnly() {
        #expect(AmountInput.minorUnits(from: "12,34") == 1234)
        #expect(AmountInput.minorUnits(from: "12,345") == nil)
    }
}

struct TradeMathTests {
    @Test func totalIsRoundedToTheCent() {
        // 0,5 × 123,4567 = 61,72835 → 61,73
        #expect(TradeMath.total(quantity: 50_000_000, unitPrice: 12_345_670_000) == 6173)
        // 3 × 0,00001234 = 0,00003702 → 0,00
        #expect(TradeMath.total(quantity: 300_000_000, unitPrice: 1234) == 0)
        // 12 × 110 = 1.320,00
        #expect(TradeMath.total(quantity: 1_200_000_000, unitPrice: 11_000_000_000) == 132_000)
    }

    @Test func unitPriceComesFromAmountAndQuantity() {
        #expect(TradeMath.unitPrice(amount: 132_000, quantity: 1_200_000_000) == 110)
        #expect(TradeMath.unitPriceUnits(amount: 100, quantity: 300_000_000) == 33_333_333)
        #expect(TradeMath.unitPrice(amount: 100, quantity: 0) == 0)
    }
}

struct AssetDraftTests {
    @Test func symbolIsNormalized() throws {
        let draft = AssetDraft(name: "  Vanguard FTSE All-World ", symbol: " vwce ", kind: .etf)
        try draft.validate()
        #expect(draft.normalizedName == "Vanguard FTSE All-World")
        #expect(draft.normalizedSymbol == "VWCE")
        #expect(AssetDraft(name: "Oro", symbol: "  ", kind: .commodity).normalizedSymbol == nil)
    }

    @Test func nameIsRequiredAndLimited() {
        #expect(throws: AssetDraftError.nameEmpty) {
            try AssetDraft(name: "   ", kind: .stock).validate()
        }
        #expect(throws: AssetDraftError.nameTooLong) {
            try AssetDraft(name: String(repeating: "a", count: 61), kind: .stock).validate()
        }
        // Anche il simbolo è obbligatorio (PIANO-ANAGRAFICA-ASSET, decisione 8).
        #expect(throws: AssetDraftError.symbolEmpty) {
            try AssetDraft(name: "Oro", symbol: "  ", kind: .commodity).validate()
        }
        #expect(throws: AssetDraftError.symbolEmpty) {
            try AssetDraft(name: "Oro", kind: .commodity).validate()
        }
        #expect(throws: AssetDraftError.symbolTooLong) {
            try AssetDraft(name: "Azione", symbol: String(repeating: "A", count: 13), kind: .stock).validate()
        }
    }
}

struct AssetTradeDraftTests {
    let day = Day(year: 2026, month: 12, day: 5)!

    @Test func validDraftPasses() throws {
        try AssetTradeDraft(kind: .buy, quantity: 1, amount: 1, date: day).validate()
    }

    @Test func quantityAndAmountMustBePositive() {
        #expect(throws: AssetTradeError.quantityNotPositive) {
            try AssetTradeDraft(kind: .buy, quantity: 0, amount: 100, date: day).validate()
        }
        #expect(throws: AssetTradeError.amountNotPositive) {
            try AssetTradeDraft(kind: .sell, quantity: 100, amount: 0, date: day).validate()
        }
    }

    @Test func noteHasMaximumLength() throws {
        try AssetTradeDraft(kind: .opening, quantity: 1, amount: 1, date: day, note: String(repeating: "a", count: 200)).validate()
        #expect(throws: AssetTradeError.noteTooLong) {
            try AssetTradeDraft(kind: .opening, quantity: 1, amount: 1, date: day, note: String(repeating: "a", count: 201)).validate()
        }
    }

    @Test func liquidityChangeDependsOnKind() {
        #expect(AssetTradeKind.buy.liquidityChange(amount: 500) == -500)
        #expect(AssetTradeKind.sell.liquidityChange(amount: 500) == 500)
        #expect(AssetTradeKind.opening.liquidityChange(amount: 500) == 0)
    }
}

/// Metodo del costo medio (§ 6.4).
struct AssetPositionTests {
    let asset = AssetID()
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Quantità intere per leggibilità; `amount` in unità minori.
    func trade(_ kind: AssetTradeKind, _ quantity: Int64, _ amount: Int64, day: Int, order: Int = 0) -> AssetTrade {
        AssetTrade(
            id: AssetTradeID(),
            assetID: asset,
            kind: kind,
            quantity: quantity * AssetUnits.perUnit,
            amount: amount,
            date: Day(year: 2026, month: 1, day: day)!,
            note: nil,
            createdAt: start.addingTimeInterval(TimeInterval(order)),
            updatedAt: start
        )
    }

    @Test func buysAtDifferentPricesAverageTheCost() throws {
        // 10 a 100 € e 10 a 120 €: PMC 110 €.
        let position = try AssetPosition(trades: [trade(.buy, 10, 100_000, day: 1), trade(.buy, 10, 120_000, day: 2)])
        #expect(position.quantity == 20 * AssetUnits.perUnit)
        #expect(position.costBasisMinorUnits == 220_000)
        #expect(position.averageCost == 110)
        #expect(position.realized == 0)
    }

    @Test func partialSaleKeepsAverageCostAndRealizes() throws {
        // PMC 110 €; vendita di 5 a 130 €: realizzato (130 − 110) × 5 = 100 €.
        let position = try AssetPosition(trades: [
            trade(.buy, 10, 100_000, day: 1),
            trade(.buy, 10, 120_000, day: 2),
            trade(.sell, 5, 65_000, day: 3),
        ])
        #expect(position.quantity == 15 * AssetUnits.perUnit)
        #expect(position.averageCost == 110)
        #expect(position.costBasisMinorUnits == 165_000)
        #expect(position.realizedMinorUnits == 10_000)
    }

    @Test func fullSaleResetsCostAndNewBuyStartsOver() throws {
        var position = try AssetPosition(trades: [
            trade(.buy, 3, 10_000, day: 1),
            trade(.sell, 3, 9_000, day: 2),
        ])
        #expect(!position.isOpen)
        #expect(position.costBasis == 0)
        #expect(position.averageCost == nil)
        #expect(position.realizedMinorUnits == -1_000)

        try position.apply(.buy, quantity: 2 * AssetUnits.perUnit, amount: 5_000)
        #expect(position.averageCost == 25)
        #expect(position.realizedMinorUnits == -1_000, "Il realizzato resta")
    }

    @Test func openingCountsLikeABuy() throws {
        let position = try AssetPosition(trades: [trade(.opening, 4, 40_000, day: 1), trade(.buy, 4, 48_000, day: 2)])
        #expect(position.averageCost == 110)
    }

    @Test func tradesAreReplayedInDateOrder() throws {
        // La vendita è inserita prima nell'array, ma avviene dopo l'acquisto.
        let position = try AssetPosition(trades: [trade(.sell, 1, 1_500, day: 5), trade(.buy, 2, 2_000, day: 1)])
        #expect(position.quantity == AssetUnits.perUnit)
    }

    @Test func sameDayUsesCreationOrder() throws {
        let buy = trade(.buy, 1, 1_000, day: 1, order: 0)
        let sell = trade(.sell, 1, 1_200, day: 1, order: 1)
        #expect(try AssetPosition(trades: [sell, buy]).quantity == 0)
    }

    @Test func saleBeyondHoldingsIsRejected() {
        #expect(throws: AssetTradeError.insufficientQuantity(available: 2 * AssetUnits.perUnit)) {
            try AssetPosition(trades: [trade(.buy, 2, 2_000, day: 1), trade(.sell, 3, 3_000, day: 2)])
        }
        // Prima dell'acquisto non c'era nulla da vendere.
        #expect(throws: AssetTradeError.insufficientQuantity(available: 0)) {
            try AssetPosition(trades: [trade(.sell, 1, 1_000, day: 1), trade(.buy, 2, 2_000, day: 2)])
        }
    }

    @Test func fractionalQuantities() throws {
        var position = AssetPosition()
        // 0,015 BTC per 1.200 €, poi vendita di 0,005 BTC.
        try position.apply(.buy, quantity: 1_500_000, amount: 120_000)
        try position.apply(.sell, quantity: 500_000, amount: 45_000)
        #expect(position.quantity == 1_000_000)
        #expect(position.costBasisMinorUnits == 80_000)
        #expect(position.realizedMinorUnits == 5_000)
    }
}

struct AssetHoldingTests {
    let account = AccountID()

    func holding(price: Int64?, trades: [(AssetTradeKind, Int64, Int64)]) throws -> AssetHolding {
        var position = AssetPosition()
        for (kind, quantity, amount) in trades {
            try position.apply(kind, quantity: quantity * AssetUnits.perUnit, amount: amount)
        }
        let asset = Asset(
            id: AssetID(), accountID: account, instrumentID: InstrumentID(), name: "Vanguard FTSE All-World", symbol: "VWCE", kind: .etf,
            currency: "EUR", currentPrice: price, currentPriceDate: nil, isArchived: false, sortOrder: 0,
            createdAt: Date(), updatedAt: Date()
        )
        return AssetHolding(asset: asset, position: position, accountName: "Broker")
    }

    @Test func valueAndProfit() throws {
        // 12 quote a PMC 110 €, prezzo attuale 117,04 €: valore 1.404,48 €, +6,4 %.
        let holding = try holding(price: 11_704_000_000, trades: [(.buy, 12, 132_000)])
        #expect(holding.value == 140_448)
        #expect(holding.unrealized == 8_448)
        // Da testo: un letterale decimale passerebbe da `Double`.
        #expect(holding.unrealizedFraction == Decimal(string: "0.064"))
    }

    @Test func loss() throws {
        let holding = try holding(price: 9_000_000_000, trades: [(.buy, 10, 100_000)])
        #expect(holding.unrealized == -10_000)
        #expect(holding.unrealizedFraction == Decimal(string: "-0.1"))
    }

    @Test func withoutPriceValueIsCostAndNoProfit() throws {
        let holding = try holding(price: nil, trades: [(.opening, 5, 50_000)])
        #expect(!holding.hasPrice)
        #expect(holding.value == 50_000)
        #expect(holding.unrealized == nil)
        #expect(holding.unrealizedFraction == nil)
    }

    @Test func closedPositionHasNoValueOrUnrealized() throws {
        let holding = try holding(price: 12_000_000_000, trades: [(.buy, 1, 10_000), (.sell, 1, 12_000)])
        #expect(holding.value == 0)
        #expect(holding.unrealized == nil)
        #expect(holding.position.realizedMinorUnits == 2_000)
    }

    @Test func shortNamePrefersSymbol() throws {
        #expect(try holding(price: nil, trades: []).asset.shortName == "VWCE")
    }
}

/// Liquidità, asset e patrimonio (§ 6.4).
struct AccountBalanceAssetTests {
    func account(initial: Int64) -> Account {
        Account(
            id: AccountID(), name: "Broker", currency: "EUR", initialBalance: initial, isArchived: false,
            sortOrder: 0, createdAt: Date(), updatedAt: Date()
        )
    }

    @Test func buysAndSellsChangeLiquidity() {
        let balance = AccountBalance(account: account(initial: 100_000), bought: 30_000, sold: 5_000, assetsValue: 32_000, openAssetCount: 1)
        #expect(balance.balance == 75_000)
        #expect(balance.netWorth == 107_000)
        #expect(balance.hasAssets)
    }

    @Test func totalsIncludeEveryAccount() {
        let balances = [
            AccountBalance(account: account(initial: 1_000), assetsValue: 500, openAssetCount: 1),
            AccountBalance(account: account(initial: 2_000)),
        ]
        #expect(AccountBalance.total(of: balances) == 3_000)
        #expect(AccountBalance.totalAssets(of: balances) == 500)
        #expect(AccountBalance.totalNetWorth(of: balances) == 3_500)
    }

    @Test func accountWithoutAssetsIsUnchanged() {
        let balance = AccountBalance(account: account(initial: 1_000), income: 500, expense: 200)
        #expect(balance.balance == 1_300)
        #expect(balance.netWorth == 1_300)
        #expect(!balance.hasAssets)
    }
}

/// Acquisti e vendite tra i movimenti (§ 8.3, § 8.9).
struct AssetMovementTests {
    func item(_ kind: AssetTradeKind, symbol: String? = "VWCE", note: String? = nil) -> AssetTradeListItem {
        let account = AccountID()
        let asset = Asset(
            id: AssetID(), accountID: account, instrumentID: InstrumentID(), name: "Vanguard FTSE All-World", symbol: symbol, kind: .etf,
            currency: "EUR", currentPrice: nil, currentPriceDate: nil, isArchived: false, sortOrder: 0,
            createdAt: Date(), updatedAt: Date()
        )
        let trade = AssetTrade(
            id: AssetTradeID(), assetID: asset.id, kind: kind, quantity: 1_250_000_000, amount: 137_500,
            date: Day(year: 2026, month: 12, day: 5)!, note: note, createdAt: Date(), updatedAt: Date()
        )
        return AssetTradeListItem(trade: trade, asset: asset, accountName: "Broker")
    }

    @Test func queryIncludesTradesOnlyWithoutCategory() {
        #expect(MovementQuery().includesAssetTrades)
        #expect(MovementQuery(kind: .investment).includesAssetTrades)
        #expect(!MovementQuery(kind: .investment).includesOperations)
        #expect(!MovementQuery(kind: .investment).includesTransfers)
        #expect(!MovementQuery(kind: .income).includesAssetTrades, "Entrate e Uscite sono le operazioni")
        #expect(!MovementQuery(kind: .transfer).includesAssetTrades)
        #expect(!MovementQuery(categoryID: CategoryID()).includesAssetTrades)
        #expect(MovementKind.investment.operationKind == nil)
    }

    @Test func signedAmountFollowsLiquidity() {
        #expect(MovementListItem.assetTrade(item(.buy)).signedAmount(for: nil) == -137_500)
        #expect(MovementListItem.assetTrade(item(.sell)).signedAmount(for: AccountID()) == 137_500)
    }

    @Test func routesAndEditorForATrade() {
        let trade = item(.buy)
        let id = MovementListItem.assetTrade(trade).id
        #expect(id == .assetTrade(trade.id))
        #expect(HistoryRoute(id) == .assetTrade(trade.id))
        #expect(HomeRoute(id) == .assetTrade(trade.id))
        #expect(AccountsRoute(id) == .assetTrade(trade.id))
        #expect(EditorRequest(editing: id) == .editTrade(trade.id))
    }

    @Test func csvHasOneRowPerTrade() throws {
        let data = CSVDocument.data(forMovements: [.assetTrade(item(.buy, note: "PAC")), .assetTrade(item(.sell, symbol: nil))])
        let text = try #require(String(data: data.dropFirst(3), encoding: .utf8))
        let lines = text.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(lines[1] == "2026-12-05;Acquisto;1375,00;EUR;;Broker;VWCE, 12,5 quote — PAC")
        #expect(lines[2] == "2026-12-05;Vendita;1375,00;EUR;;Broker;Vanguard FTSE All-World, 12,5 quote")
    }
}

/// Trasferimenti di asset: il costo di carico segue le quote (PIANO-ASSET § 5).
struct AssetPortfolioTests {
    let source = AssetID()
    let target = AssetID()
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func trade(_ asset: AssetID, _ kind: AssetTradeKind, _ quantity: Int64, _ amount: Int64, day: Int) -> AssetTrade {
        AssetTrade(
            id: AssetTradeID(), assetID: asset, kind: kind, quantity: quantity * AssetUnits.perUnit, amount: amount,
            date: Day(year: 2026, month: 1, day: day)!, note: nil, createdAt: start, updatedAt: start
        )
    }

    func transfer(_ quantity: Int64, day: Int, from: AssetID? = nil, to: AssetID? = nil) -> AssetTransfer {
        AssetTransfer(
            id: AssetTransferID(), fromAssetID: from ?? source, toAssetID: to ?? target,
            quantity: quantity * AssetUnits.perUnit, date: Day(year: 2026, month: 1, day: day)!,
            note: nil, createdAt: start, updatedAt: start
        )
    }

    @Test func transferKeepsAverageCostOnBothSides() throws {
        // 10 a 100 € e 10 a 120 €: PMC 110 €. Se ne spostano 5.
        let portfolio = try AssetPortfolio(
            trades: [trade(source, .buy, 10, 100_000, day: 1), trade(source, .buy, 10, 120_000, day: 2)],
            transfers: [transfer(5, day: 3)]
        )
        let from = portfolio.position(of: source)
        let to = portfolio.position(of: target)
        #expect(from.quantity == 15 * AssetUnits.perUnit)
        #expect(from.averageCost == 110)
        #expect(to.quantity == 5 * AssetUnits.perUnit)
        #expect(to.averageCost == 110)
        #expect(from.realized == 0 && to.realized == 0, "Nessun profitto realizzato")
        #expect(from.costBasisMinorUnits + to.costBasisMinorUnits == 220_000)
    }

    @Test func receivedQuotesMixWithExistingOnes() throws {
        // La destinazione aveva 5 a 200 €; ne arrivano 5 a 100 €: PMC 150 €.
        let portfolio = try AssetPortfolio(
            trades: [trade(source, .buy, 5, 50_000, day: 1), trade(target, .buy, 5, 100_000, day: 1)],
            transfers: [transfer(5, day: 2)]
        )
        #expect(portfolio.position(of: target).averageCost == 150)
        #expect(!portfolio.position(of: source).isOpen)
    }

    @Test func destinationSalesUseTheReceivedCost() throws {
        let portfolio = try AssetPortfolio(
            trades: [trade(source, .buy, 4, 40_000, day: 1), trade(target, .sell, 2, 30_000, day: 3)],
            transfers: [transfer(4, day: 2)]
        )
        #expect(portfolio.position(of: target).realizedMinorUnits == 10_000, "(150 − 100) × 2")
    }

    @Test func transferBeyondHoldingsIsRejected() {
        #expect(throws: AssetTradeError.insufficientQuantity(available: 3 * AssetUnits.perUnit)) {
            try AssetPortfolio(trades: [trade(source, .buy, 3, 3_000, day: 1)], transfers: [transfer(4, day: 2)])
        }
        // Prima dell'acquisto non c'era nulla.
        #expect(throws: AssetTradeError.insufficientQuantity(available: 0)) {
            try AssetPortfolio(trades: [trade(source, .buy, 3, 3_000, day: 2)], transfers: [transfer(1, day: 1)])
        }
    }

    @Test func saleOfReceivedQuotesNeedsTheTransfer() {
        // Senza il trasferimento la vendita della destinazione resta scoperta.
        #expect(throws: AssetTradeError.insufficientQuantity(available: 0)) {
            try AssetPortfolio(trades: [trade(source, .buy, 2, 2_000, day: 1), trade(target, .sell, 1, 1_500, day: 3)], transfers: [])
        }
    }

    @Test func chainedTransfersCarryTheCost() throws {
        let third = AssetID()
        let portfolio = try AssetPortfolio(
            trades: [trade(source, .opening, 2, 20_000, day: 1)],
            transfers: [transfer(2, day: 2), transfer(1, day: 3, from: target, to: third)]
        )
        #expect(portfolio.position(of: third).averageCost == 100)
        #expect(portfolio.position(of: target).quantity == AssetUnits.perUnit)
    }

    @Test func draftRules() {
        let day = Day(year: 2026, month: 1, day: 1)!
        #expect(throws: AssetTradeError.quantityNotPositive) {
            try AssetTransferDraft(quantity: 0, date: day).validate()
        }
        #expect(throws: AssetTradeError.noteTooLong) {
            try AssetTransferDraft(quantity: 1, date: day, note: String(repeating: "a", count: 201)).validate()
        }
        #expect(AssetTransferDraft(quantity: 1, date: day, note: "  ").normalizedNote == nil)
    }
}

/// Trasferimenti di asset tra i movimenti (PIANO-ASSET § 5.3).
struct AssetTransferMovementTests {
    func item(note: String? = nil) -> AssetTransferListItem {
        func asset(_ account: AccountID) -> Asset {
            Asset(
                id: AssetID(), accountID: account, instrumentID: InstrumentID(), name: "Bitcoin", symbol: "BTC", kind: .crypto, currency: "EUR",
                currentPrice: nil, currentPriceDate: nil, isArchived: false, sortOrder: 0, createdAt: Date(), updatedAt: Date()
            )
        }
        let from = asset(AccountID())
        let to = asset(AccountID())
        let transfer = AssetTransfer(
            id: AssetTransferID(), fromAssetID: from.id, toAssetID: to.id, quantity: 150_000_000,
            date: Day(year: 2026, month: 12, day: 6)!, note: note, createdAt: Date(), updatedAt: Date()
        )
        return AssetTransferListItem(transfer: transfer, fromAsset: from, toAsset: to, fromAccountName: "Exchange", toAccountName: "Wallet")
    }

    @Test func isAnInvestmentWithoutAmount() {
        let movement = MovementListItem.assetTransfer(item())
        #expect(movement.signedAmount(for: nil) == nil)
        #expect(movement.currency == "EUR")
        #expect(MovementQuery(kind: .investment).includesAssetTransfers)
        #expect(!MovementQuery(kind: .transfer).includesAssetTransfers, "Trasferimenti: solo quelli di liquidità")
        #expect(!MovementQuery(categoryID: CategoryID()).includesAssetTransfers)
    }

    @Test func routesAndEditor() {
        let transfer = item()
        let id = MovementListItem.assetTransfer(transfer).id
        #expect(HistoryRoute(id) == .assetTransfer(transfer.id))
        #expect(HomeRoute(id) == .assetTransfer(transfer.id))
        #expect(AccountsRoute(id) == .assetTransfer(transfer.id))
        #expect(EditorRequest(editing: id) == .editAssetTransfer(transfer.id))
    }

    @Test func csvRowHasNoAmount() throws {
        let data = CSVDocument.data(forMovements: [.assetTransfer(item(note: "cold wallet"))])
        let text = try #require(String(data: data.dropFirst(3), encoding: .utf8))
        let lines = text.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(lines[1] == "2026-12-06;Trasferimento asset;;EUR;;Exchange → Wallet;BTC, 1,5 quote — cold wallet")
    }
}
