#!/usr/bin/env python3
"""Crea un database di prova per le demo: un file `.homefinances` non protetto da password, da importare
con Impostazioni › Dati › Importa database.

Due anni di movimenti realistici (dicembre 2024 – oggi) su cinque conti: stipendio, affitto, utenze, spesa,
carta di credito saldata ogni mese, contanti, risparmi e un conto broker con ETF, azioni e oro già posseduto,
prezzi a fine mese e una vendita.

Lo schema non è riscritto qui: si legge l'SQL delle migrazioni da `Packages/Persistence/AppDatabase.swift`,
così il file ha esattamente lo schema che l'app crea, che l'import controlla (§ 10.4).

Uso:  python3 scripts/make_demo_database.py [percorso di uscita]
"""

from __future__ import annotations

import random
import re
import sqlite3
import sys
import uuid
from datetime import date, datetime, timedelta, timezone
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP_DATABASE = ROOT / "Packages" / "Persistence" / "AppDatabase.swift"
DEFAULT_OUTPUT = ROOT / "demo" / "Home Finances demo.homefinances"

START = date(2024, 12, 1)
TODAY = date.today()
CURRENCY = "EUR"
UNITS = 100_000_000  # quantità e prezzi degli asset: 8 decimali (`AssetUnits.perUnit`)

random.seed(20261208)


# MARK: Schema dalle migrazioni dell'app

def migration_sql(identifier: str) -> str:
    """Il testo SQL di `registerMigration(identifier)`, come lo vede Swift: senza il rientro del `\"\"\"` finale."""
    source = APP_DATABASE.read_text(encoding="utf-8")
    start = source.index(f'migrator.registerMigration("{identifier}")')
    opening = source.index('try db.execute(sql: """\n', start) + len('try db.execute(sql: """\n')
    closing = re.compile(r'\n( *)"""\)').search(source, opening)
    indent = len(closing.group(1))
    lines = source[opening:closing.start()].split("\n")
    return "\n".join(line[indent:] if line.strip() else "" for line in lines)


# MARK: Supporto

def new_id() -> str:
    return str(uuid.uuid4()).upper()


def cents(euros) -> int:
    return int((Decimal(str(euros)) * 100).quantize(Decimal(1), rounding=ROUND_HALF_UP))


def timestamp(day: date, hour: int | None = None) -> str:
    moment = datetime(day.year, day.month, day.day, hour if hour is not None else random.randint(7, 20),
                      random.randint(0, 59), random.randint(0, 59), random.randint(0, 999) * 1000,
                      tzinfo=timezone.utc)
    return moment.strftime("%Y-%m-%dT%H:%M:%S.") + f"{moment.microsecond // 1000:03d}Z"


def months(first: date, last: date):
    year, month = first.year, first.month
    while (year, month) <= (last.year, last.month):
        yield year, month
        year, month = (year + 1, 1) if month == 12 else (year, month + 1)


def day_of(year: int, month: int, day: int) -> date | None:
    """Il giorno, se esiste e non è dopo oggi; un 31 che non c'è diventa l'ultimo del mese."""
    while day > 28:
        try:
            date(year, month, day)
            break
        except ValueError:
            day -= 1
    result = date(year, month, day)
    return result if START <= result <= TODAY else None


def amount(low, high) -> int:
    return cents(round(random.uniform(low, high), 2))


# MARK: Dati

ACCOUNTS = [
    # nome, tipo, colore, saldo iniziale
    ("Conto principale", "checking", "blue", 3200),
    ("Risparmi", "savings", "green", 8000),
    ("Carta di credito", "card", "purple", 0),
    ("Contanti", "cash", "mint", 120),
    ("Broker", "broker", "orange", 1500),
]

CATEGORIES = [
    # nome, tipo, simbolo, colore (DefaultData, MIGLIORIE-GRAFICHE S5) più Utenze e Viaggi
    ("Casa", "expense", "house", "brown"),
    ("Spesa", "expense", "cart", "yellow"),
    ("Trasporti", "expense", "car", "blue"),
    ("Ristoranti", "expense", "fork.knife", "orange"),
    ("Salute", "expense", "cross.case", "red"),
    ("Svago", "expense", "gamecontroller", "purple"),
    ("Abbonamenti", "expense", "repeat", "indigo"),
    ("Utenze", "expense", "bolt", "teal"),
    ("Viaggi", "expense", "airplane", "pink"),
    ("Altro", "expense", "ellipsis.circle", "gray"),
    ("Stipendio", "income", "banknote", "green"),
    ("Rimborsi", "income", "arrow.uturn.backward.circle", "teal"),
    ("Regali", "income", "gift", "pink"),
    ("Altro", "income", "ellipsis.circle", "mint"),
]

INSTRUMENTS = [
    # nome, simbolo, tipo, prezzo a dicembre 2024, crescita mensile, volatilità mensile
    ("Vanguard FTSE All-World", "VWCE", "etf", 118.40, 0.008, 0.030),
    ("iShares Core Euro Govt Bond", "IEGA", "etf", 134.90, 0.001, 0.010),
    ("Apple", "AAPL", "stock", 224.50, 0.006, 0.060),
    ("Oro fisico (grammi)", "ORO", "commodity", 81.20, 0.016, 0.030),
]


class Demo:
    def __init__(self, db: sqlite3.Connection):
        self.db = db
        self.accounts: dict[str, str] = {}
        self.balances: dict[str, int] = {}
        self.categories: dict[tuple[str, str], str] = {}
        self.instruments: dict[str, str] = {}
        self.assets: dict[str, str] = {}
        self.holdings: dict[str, int] = {}
        self.month_prices: dict[str, dict[tuple[int, int], Decimal]] = {}
        self.price_days: set[tuple[str, date]] = set()
        # Spese con la carta per mese: si saldano il 15 del mese dopo.
        self.card_spent: dict[tuple[int, int], int] = {}

    # Anagrafiche

    def create_accounts(self):
        created = timestamp(START, 8)
        for order, (name, kind, color, initial) in enumerate(ACCOUNTS):
            account_id = new_id()
            self.db.execute(
                "INSERT INTO account (id, name, currency, initial_balance, is_archived, sort_order, created_at, "
                "updated_at, kind, color) VALUES (?, ?, ?, ?, 0, ?, ?, ?, ?, ?)",
                (account_id, name, CURRENCY, cents(initial), order, created, created, kind, color),
            )
            self.accounts[name] = account_id
            self.balances[name] = cents(initial)

    def create_categories(self):
        created = timestamp(START, 8)
        for order, (name, kind, symbol, color) in enumerate(CATEGORIES):
            category_id = new_id()
            self.db.execute(
                "INSERT INTO category (id, name, kind, symbol, color, is_archived, sort_order, created_at, updated_at) "
                "VALUES (?, ?, ?, ?, ?, 0, ?, ?, ?)",
                (category_id, name, kind, symbol, color, order, created, created),
            )
            self.categories[(name, kind)] = category_id

    def create_instruments(self):
        created = timestamp(START, 8)
        for order, (name, symbol, kind, start_price, drift, volatility) in enumerate(INSTRUMENTS):
            instrument_id = new_id()
            self.db.execute(
                "INSERT INTO instrument (id, name, symbol, kind, currency, is_archived, created_at, updated_at) "
                "VALUES (?, ?, ?, ?, ?, 0, ?, ?)",
                (instrument_id, name, symbol, kind, CURRENCY, created, created),
            )
            self.instruments[symbol] = instrument_id
            asset_id = new_id()
            self.db.execute(
                "INSERT INTO asset (id, account_id, instrument_id, is_archived, sort_order, created_at, updated_at) "
                "VALUES (?, ?, ?, 0, ?, ?, ?)",
                (asset_id, self.accounts["Broker"], instrument_id, order, created, created),
            )
            self.assets[symbol] = asset_id
            self.holdings[symbol] = 0
            # Prezzo a fine mese: una passeggiata casuale con una tendenza.
            price = Decimal(str(start_price))
            prices = {}
            for year, month in months(START, TODAY):
                prices[(year, month)] = price
                change = random.gauss(drift, volatility)
                price = (price * Decimal(str(1 + change))).quantize(Decimal("0.01"))
            self.month_prices[symbol] = prices

    # Prezzi

    def price_on(self, symbol: str, day: date) -> Decimal:
        """Tra il prezzo di fine del mese prima e quello di fine mese, con un po' di rumore."""
        prices = self.month_prices[symbol]
        current = prices[(day.year, day.month)]
        previous_month = (day.year - 1, 12) if day.month == 1 else (day.year, day.month - 1)
        previous = prices.get(previous_month, current)
        fraction = Decimal(day.day) / Decimal(31)
        noise = Decimal(str(1 + random.gauss(0, 0.004)))
        return ((previous + (current - previous) * fraction) * noise).quantize(Decimal("0.01"))

    def add_month_end_prices(self):
        """Il prezzo inserito a mano alla fine di ogni mese; per il mese in corso, ieri."""
        for symbol, prices in self.month_prices.items():
            for (year, month), price in prices.items():
                last = day_of(year, month, 31) or (TODAY - timedelta(days=1))
                if last >= TODAY:
                    last = TODAY - timedelta(days=1)
                if (symbol, last) in self.price_days:
                    continue
                self.db.execute(
                    "INSERT INTO instrument_price (instrument_id, date, price, source, updated_at) "
                    "VALUES (?, ?, ?, 'manual', ?)",
                    (self.instruments[symbol], last.isoformat(), int(price * UNITS), timestamp(last, 19)),
                )
                self.price_days.add((symbol, last))

    # Movimenti

    def track(self, account: str, delta: int, day: date):
        self.balances[account] += delta
        if account == "Carta di credito" and delta < 0:
            key = (day.year, day.month)
            self.card_spent[key] = self.card_spent.get(key, 0) - delta

    def operation(self, day: date | None, kind: str, category: str, euros_cents: int, account: str, note: str | None):
        if day is None:
            return
        created = timestamp(day)
        self.db.execute(
            "INSERT INTO operation (id, kind, amount, currency, date, account_id, category_id, note, created_at, "
            "updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (new_id(), kind, euros_cents, CURRENCY, day.isoformat(), self.accounts[account],
             self.categories[(category, kind)], note, created, created),
        )
        self.track(account, euros_cents if kind == "income" else -euros_cents, day)

    def expense(self, day, category, euros_cents, account, note=None):
        self.operation(day, "expense", category, euros_cents, account, note)

    def income(self, day, category, euros_cents, account="Conto principale", note=None):
        self.operation(day, "income", category, euros_cents, account, note)

    def transfer(self, day: date | None, euros_cents: int, source: str, destination: str, note: str | None = None):
        if day is None or euros_cents <= 0:
            return
        created = timestamp(day)
        self.db.execute(
            "INSERT INTO transfer (id, amount, currency, date, from_account_id, to_account_id, note, created_at, "
            "updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (new_id(), euros_cents, CURRENCY, day.isoformat(), self.accounts[source], self.accounts[destination],
             note, created, created),
        )
        self.track(source, -euros_cents, day)
        self.track(destination, euros_cents, day)

    def trade(self, day: date | None, kind: str, symbol: str, quantity: Decimal, price: Decimal, note=None):
        """Acquisto, vendita o carico di un asset del Broker, con il prezzo del giorno (`source` trade)."""
        if day is None:
            return
        units = int(quantity * UNITS)
        total = cents(quantity * price)
        if kind == "sell":
            assert units <= self.holdings[symbol], f"vendita oltre le quote di {symbol}"
        if kind == "buy":
            assert total <= self.balances["Broker"], f"acquisto oltre la liquidità del Broker il {day}"
        created = timestamp(day, 10)
        self.db.execute(
            "INSERT INTO asset_trade (id, asset_id, kind, quantity, amount, date, note, created_at, updated_at) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (new_id(), self.assets[symbol], kind, units, total, day.isoformat(), note, created, created),
        )
        self.holdings[symbol] += -units if kind == "sell" else units
        if kind == "buy":
            self.track("Broker", -total, day)
        elif kind == "sell":
            self.track("Broker", total, day)
        # Il prezzo di un acquisto o di una vendita vale per quel giorno; un carico non è un prezzo di mercato.
        if kind != "opening" and (symbol, day) not in self.price_days:
            unit_price = (Decimal(total) / 100 / quantity).quantize(Decimal("0.00000001"), rounding=ROUND_HALF_UP)
            self.db.execute(
                "INSERT INTO instrument_price (instrument_id, date, price, source, updated_at) "
                "VALUES (?, ?, ?, 'trade', ?)",
                (self.instruments[symbol], day.isoformat(), int(unit_price * UNITS), created),
            )
            self.price_days.add((symbol, day))

    # Il racconto dei due anni

    def generate(self):
        broker = "Broker"
        # Oro già posseduto prima dell'inizio, registrato come carico: 60 g pagati 70 €/g.
        self.trade(START, "opening", "ORO", Decimal(60), Decimal("70.00"), note="Lingottini di famiglia")

        groceries = ["Esselunga", "Coop", "Conad", "Lidl", "Carrefour", "Mercato rionale"]
        restaurants = ["Pizzeria Da Michele", "Trattoria La Pergola", "Sushi Zen", "Bar Centrale", "Osteria del Ponte",
                       "Burger & Co", "Ristorante Il Faro"]
        fun = ["Cinema", "Libreria Feltrinelli", "Concerto", "Museo", "Bowling", "Videogioco", "Teatro"]
        other = ["Amazon", "Ferramenta", "IKEA", "Regalo compleanno", "Lavanderia", "Cartoleria"]
        health = ["Farmacia", "Farmacia", "Visita dentista", "Analisi del sangue", "Ottico"]

        for year, month in months(START, TODAY):
            raise_2026 = (year, month) >= (2026, 4)
            salary = cents(2510 if raise_2026 else 2380) + amount(0, 35)

            # Entrate
            self.income(day_of(year, month, 27), "Stipendio", salary, note="Stipendio")
            if month == 12:
                self.income(day_of(year, month, 18), "Stipendio", cents(2380), note="Tredicesima")
            if month == 7:
                self.income(day_of(year, month, 18), "Stipendio", cents(2380 if year == 2025 else 2510),
                            note="Quattordicesima")
                self.income(day_of(year, month, 23), "Rimborsi", amount(340, 460), note="Rimborso 730")
            if month == 12:
                self.income(day_of(year, month, 26), "Regali", amount(100, 180), note="Regali di Natale")
            if month == 3:
                self.income(day_of(year, month, 14), "Regali", cents(150), note="Compleanno")
            if random.random() < 0.25:
                self.income(day_of(year, month, random.randint(3, 25)), "Rimborsi", amount(15, 60),
                            note="Cena divisa con amici")
            if random.random() < 0.08:
                self.income(day_of(year, month, random.randint(3, 25)), "Altro", amount(40, 180), note="Vinted")

            # Casa e utenze dal conto principale
            self.expense(day_of(year, month, 2), "Casa", cents(780), "Conto principale", "Affitto")
            if month in (1, 4, 7, 10):
                self.expense(day_of(year, month, 10), "Casa", cents(185), "Conto principale", "Spese condominiali")
            self.expense(day_of(year, month, 12), "Utenze", cents(29.90), "Conto principale", "Fibra internet")
            if month % 2 == 1:
                winter = month in (1, 11, 12, 3)
                self.expense(day_of(year, month, 20), "Utenze", amount(70, 95) if not winter else amount(85, 130),
                             "Conto principale", "Bolletta luce")
            else:
                winter = month in (2, 12, 4)
                self.expense(day_of(year, month, 20), "Utenze", amount(140, 210) if winter else amount(35, 70),
                             "Conto principale", "Bolletta gas")
            if month in (3, 9):
                self.expense(day_of(year, month, 15), "Utenze", amount(55, 80), "Conto principale", "Acqua")

            # Spesa: ogni settimana col bancomat, al mercato in contanti
            for week_day in (4, 11, 18, 25):
                self.expense(day_of(year, month, week_day + random.randint(0, 2)), "Spesa", amount(48, 115),
                             "Conto principale", random.choice(groceries[:5]))
            for market_day in (9, 23):
                self.expense(day_of(year, month, market_day), "Spesa", amount(12, 28), "Contanti", "Mercato rionale")

            # Salute
            if random.random() < 0.6:
                self.expense(day_of(year, month, random.randint(2, 27)), "Salute", amount(8, 38), "Conto principale",
                             "Farmacia")
            if random.random() < 0.12:
                self.expense(day_of(year, month, random.randint(2, 27)), "Salute", amount(60, 140), "Conto principale",
                             random.choice(health[2:]))

            # Con la carta di credito
            for fuel_day in (6, 21):
                self.expense(day_of(year, month, fuel_day + random.randint(0, 3)), "Trasporti", amount(52, 74),
                             "Carta di credito", "Benzina")
            if random.random() < 0.3:
                self.expense(day_of(year, month, random.randint(2, 27)), "Trasporti", amount(8, 25),
                             "Carta di credito", "Parcheggio")
            for _ in range(random.randint(3, 5)):
                self.expense(day_of(year, month, random.randint(1, 28)), "Ristoranti", amount(18, 68),
                             "Carta di credito", random.choice(restaurants))
            for _ in range(random.randint(1, 3)):
                self.expense(day_of(year, month, random.randint(1, 28)), "Svago", amount(9, 55),
                             "Carta di credito", random.choice(fun))
            spotify = 11.99 if (year, month) >= (2025, 9) else 10.99
            self.expense(day_of(year, month, 3), "Abbonamenti", cents(13.99), "Carta di credito", "Netflix")
            self.expense(day_of(year, month, 8), "Abbonamenti", cents(spotify), "Carta di credito", "Spotify")
            self.expense(day_of(year, month, 1), "Abbonamenti", cents(49), "Carta di credito", "Palestra")
            if random.random() < 0.7:
                self.expense(day_of(year, month, random.randint(1, 28)), "Altro", amount(12, 85),
                             "Carta di credito", random.choice(other))

            # Viaggi
            if (year, month) == (2025, 8):
                self.expense(day_of(year, month, 4), "Viaggi", cents(238.40), "Carta di credito", "Volo per Lisbona")
                self.expense(day_of(year, month, 10), "Viaggi", cents(642), "Carta di credito", "Hotel a Lisbona")
            if (year, month) == (2026, 4):
                self.expense(day_of(year, month, 4), "Viaggi", cents(318.50), "Carta di credito", "Weekend in Toscana")
            if (year, month) == (2026, 8):
                self.expense(day_of(year, month, 3), "Viaggi", cents(412.80), "Carta di credito", "Traghetto per la Sardegna")
                self.expense(day_of(year, month, 9), "Viaggi", cents(860), "Carta di credito", "Appartamento in Sardegna")

            # Contanti: un prelievo e le piccole spese
            self.transfer(day_of(year, month, 5), cents(100), "Conto principale", "Contanti", "Prelievo")
            for _ in range(random.randint(3, 5)):
                self.expense(day_of(year, month, random.randint(1, 28)), "Spesa", amount(2.5, 9), "Contanti",
                             "Panetteria")
            for _ in range(random.randint(5, 8)):
                self.expense(day_of(year, month, random.randint(1, 28)), "Ristoranti", amount(1.4, 4.5), "Contanti",
                             "Caffè al bar")

            # Carta: il 15 si saldano le spese del mese prima, dal conto principale
            previous = (year - 1, 12) if month == 1 else (year, month - 1)
            self.transfer(day_of(year, month, 15), self.card_spent.get(previous, 0), "Conto principale",
                          "Carta di credito", "Saldo carta di credito")
            # Risparmio e investimenti
            self.transfer(day_of(year, month, 28), cents(300), "Conto principale", "Risparmi", "Risparmio del mese")
            self.transfer(day_of(year, month, 3), cents(300), "Conto principale", broker, "Piano di accumulo")

            # Broker: VWCE ogni mese, IEGA ogni trimestre, Apple una volta, una vendita
            buy_day = day_of(year, month, 6)
            if buy_day is not None:
                price = self.price_on("VWCE", buy_day)
                quantity = (Decimal(250) / price).quantize(Decimal("0.001"))
                self.trade(buy_day, "buy", "VWCE", quantity, price, note="PAC mensile")
            if month in (1, 4, 7, 10):
                bond_day = day_of(year, month, 9)
                if bond_day is not None:
                    price = self.price_on("IEGA", bond_day)
                    self.trade(bond_day, "buy", "IEGA", Decimal(1), price)
            if (year, month) == (2025, 2):
                apple_day = day_of(year, month, 12)
                self.trade(apple_day, "buy", "AAPL", Decimal(4), self.price_on("AAPL", apple_day))
            if (year, month) == (2026, 3):
                sale_day = day_of(year, month, 12)
                self.trade(sale_day, "sell", "AAPL", Decimal(2), self.price_on("AAPL", sale_day),
                           note="Vendita parziale")
            if (year, month) == (2026, 6):
                gold_day = day_of(year, month, 10)
                self.trade(gold_day, "buy", "ORO", Decimal(5), self.price_on("ORO", gold_day))

            # Un anno: un trasferimento dai risparmi per l'auto
            if (year, month) == (2025, 10):
                self.transfer(day_of(year, month, 11), cents(2500), "Risparmi", "Conto principale", "Per il tagliando e le gomme")
                self.expense(day_of(year, month, 14), "Trasporti", cents(1890), "Conto principale", "Tagliando e gomme invernali")

        self.add_month_end_prices()


def write_metadata(db: sqlite3.Connection):
    now = timestamp(TODAY, 12)
    db.executemany(
        "INSERT OR REPLACE INTO app_metadata (key, value) VALUES (?, ?)",
        [("seeded_at", timestamp(START, 8)), ("last_modified_at", now), ("last_modified_by", "Demo")],
    )


def lowest_balances(path: Path):
    """Il saldo più basso di ogni conto, giorno per giorno, come la colonna Saldo dell'app."""
    db = sqlite3.connect(path)
    sql = """
        WITH flow(account_id, date, delta) AS (
            SELECT account_id, date, CASE kind WHEN 'income' THEN amount ELSE -amount END FROM operation
            UNION ALL SELECT from_account_id, date, -amount FROM transfer
            UNION ALL SELECT to_account_id, date, amount FROM transfer
            UNION ALL SELECT s.account_id, t.date, CASE t.kind WHEN 'sell' THEN t.amount ELSE -t.amount END
                FROM asset_trade t JOIN asset s ON s.id = t.asset_id WHERE t.kind IN ('buy', 'sell')
        ),
        daily AS (SELECT account_id, date, SUM(delta) AS delta FROM flow GROUP BY account_id, date),
        running AS (
            SELECT account_id, date, SUM(delta) OVER (PARTITION BY account_id ORDER BY date) AS total FROM daily
        )
        SELECT a.name, a.initial_balance + r.total, r.date
        FROM running r JOIN account a ON a.id = r.account_id
        ORDER BY a.sort_order, r.date
        """
    lowest: dict[str, tuple[int, str]] = {}
    for name, balance, day in db.execute(sql):
        if name not in lowest or balance < lowest[name][0]:
            lowest[name] = (balance, day)
    db.close()
    return [(name, balance / 100, day) for name, (balance, day) in lowest.items()]


def main():
    output = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_OUTPUT
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists():
        output.unlink()

    db = sqlite3.connect(output)
    db.execute("PRAGMA foreign_keys = ON")
    # Come `DatabaseMigrator`: la tabella delle migrazioni, poi v1 e v2 con il loro SQL.
    db.execute("CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY)")
    db.executescript(migration_sql("v1"))
    db.execute("INSERT INTO app_metadata (key, value) VALUES (?, ?)", ("database_id", new_id()))
    db.execute("INSERT INTO grdb_migrations (identifier) VALUES ('v1')")
    db.executescript(migration_sql("v2"))
    db.execute("INSERT INTO grdb_migrations (identifier) VALUES ('v2')")

    demo = Demo(db)
    demo.create_accounts()
    demo.create_categories()
    demo.create_instruments()
    demo.generate()
    write_metadata(db)
    db.commit()

    # Gli stessi controlli dell'import che si possono fare da qui (§ 10.4).
    assert db.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
    assert db.execute("PRAGMA foreign_key_check").fetchone() is None
    assert db.execute("SELECT 1 FROM sqlite_master WHERE type IN ('trigger', 'view')").fetchone() is None
    db.execute("VACUUM")
    db.close()

    counts = sqlite3.connect(output)
    summary = {table: counts.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
               for table in ("operation", "transfer", "asset_trade", "instrument_price")}
    counts.close()
    print(f"Creato: {output}")
    print(f"Periodo: {START.isoformat()} – {TODAY.isoformat()}")
    print("Righe: " + ", ".join(f"{name} {count}" for name, count in summary.items()))
    print("Saldi finali: " + ", ".join(f"{name} {value / 100:.2f} €" for name, value in demo.balances.items()))
    print("Minimi: " + ", ".join(f"{name} {value:.2f} € il {day}" for name, value, day in lowest_balances(output)))


if __name__ == "__main__":
    main()
