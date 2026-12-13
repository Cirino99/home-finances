# Specifica di progetto — Home Finances

> Repository: `home-finances` · Progetto Xcode: `HomeFinances`

> Documento base per lo sviluppo. Raccoglie le decisioni prese su piattaforme, stack, sicurezza, modello dati, navigazione e schermate.
> Le voci marcate **[DA CONFERMARE]** sono proposte non ancora approvate.
> Versione 1.38 — 13 dicembre 2026
> **Modifiche:**
> - 1.38 — nelle Statistiche del Mac l'andamento di 12 mesi e le tabelle di mesi e anni seguono "Includi investimenti"; i segmenti Mesi e Anni contano sempre acquisti e vendite (§ 8.10).
> - 1.37 — nelle Statistiche anche "Acquisti di asset" e "Vendite di asset" si aprono, sui soli acquisti o sole vendite del periodo, su iPhone, iPad e Mac (§ 8.3, § 8.10).
> - 1.36 — migliorie grafiche, passo 9b (M4): sul Mac data con il `DatePicker` di sistema e PIN senza tastierino; annuncio VoiceOver per il PIN errato e il blocco; Impostazioni in fondo alla sidebar dell'iPad (§ 7.4, § 8.1, § 8.5).
> - 1.35 — migliorie grafiche, passo 9a (G4): Storico con ricerca sempre in vista, filtro Periodo (mese o anno qualsiasi con movimenti) e totale netto di ogni giorno; filtri nel menu su iPhone e iPad, a pillola sul Mac, anche nei Movimenti (§ 8.3).
> - 1.34 — migliorie grafiche, passo 8b (C2): patrimonio con l'andamento a fine mese (6 mesi su iPhone e iPad, 12 sul Mac), asset valutati con l'ultimo prezzo noto o al costo di carico; riquadro Patrimonio nel Riepilogo del Mac, aperto dal totale in fondo alla sidebar; grafico del conto del Mac con il valore degli asset (§ 6.4, § 8.2, § 8.7).
> - 1.33 — migliorie grafiche, passo 8a (C3, S5): tipo e colore del conto con la migrazione `v2`, icona del tipo nelle righe dei conti, negli editor e nei trasferimenti; colori delle categorie predefinite (§ 6.2, § 8.6, § 8.7, § 10.4).
> - 1.32 — migliorie grafiche, passo 7d (M6): Statistiche del Mac con riepilogo, barre, andamento di 12 mesi e tabella delle categorie; nella vista Anno le tabelle dei mesi e degli anni; Movimenti del Mac senza i segmenti Mesi e Anni (§ 7.4, § 8.10).
> - 1.31 — migliorie grafiche, passo 7c (M5): conto del Mac come estratto conto con grafico, colonna Saldo, tabella degli asset e inspector; menu Conto; azioni del conto condivise con Gestisci conti (§ 7.4, § 8.7).
> - 1.30 — migliorie grafiche, passi 7a e 7b (M1, M2): finestra del Mac con sidebar (Riepilogo, Movimenti, Statistiche, conti, Strumenti, patrimonio); Movimenti in tabella con ricerca su tutti i periodi e inspector; dettagli dei movimenti in un contenitore comune; categoria dalla Home sempre sulle Statistiche (§ 7.4, § 8.3).
> - 1.29 — migliorie grafiche, passo 6 (M3): Impostazioni del Mac nella scena `Settings` con i riquadri Generale, Sicurezza, Dati, Conti e Categorie; conti e categorie con + e −; versione e licenze in "Informazioni su Home Finances" (§ 7.4, § 8.6).
> - 1.28 — migliorie grafiche, passo 5 di [MIGLIORIE-GRAFICHE.md](MIGLIORIE-GRAFICHE.md): movimenti del conto dentro Conti, con filtri a pillola, raggruppati per mese e "Mostra tutti" nello stesso stack, al posto di "Vedi tutti nello Storico"; "Trasferisci" nel dettaglio del conto su iPhone; sezione Investimenti con valore, profitto e strumenti (§ 7.1, § 7.3, § 8.7).
> - 1.27 — migliorie grafiche, passi 1–4 di [MIGLIORIE-GRAFICHE.md](MIGLIORIE-GRAFICHE.md):
>   - "Nuovo movimento" nell'accessorio della tab bar, icone su fondo tinto, colori per "Aumenta contrasto" (§ 7.2, § 9);
>   - Statistiche come quarto segmento dello Storico, investimenti esclusi di default (§ 8.3, § 8.10, § 10.5);
>   - inserimento rapido delle nuove operazioni su iPhone e iPad (§ 8.5);
>   - Home con saldo, barra, confronto e spese per categoria; Statistiche con periodo in un menu e barre ordinate; movimenti di una categoria in un periodo (§ 8.2, § 8.3, § 8.10);
>   - confronto con la media degli ultimi 3 mesi o con l'anno precedente ([CONFRONTO-MEDIA.md](CONFRONTO-MEDIA.md)); righe di "Spese per categoria" in Home ([HOME-CATEGORIE.md](HOME-CATEGORIE.md)).
> - 1.26 — report CSV di un mese o di un anno dalle Statistiche: riepilogo per categoria, totali e saldo, poi i movimenti del periodo (§ 8.10, § 10.5).
> - 1.25 — backup di sistema esclusi di default: l'utente li include nelle Impostazioni. Le installazioni di prima restano incluse (§ 5.5, decisione 7).
> - 1.24 — Statistiche: entrate e uscite di un mese o di un anno per categoria, con grafico a ciambella e quote, aperte dalla toolbar dello Storico, di un mese o di un anno (§ 8.3, § 8.10).
> - 1.23 — database consolidato prima del rilascio: una sola migrazione `v1` con lo schema finale, nomi unici per conti e categorie, simbolo obbligatorio, date controllate e indice per i saldi (§ 6.2). Copia di sicurezza prima di ogni migrazione futura (§ 6.2). Tolti la migrazione dei database di prima della cifratura e lo sblocco con il vecchio token di Face ID (§ 5.7), e l'import dei file delle versioni di sviluppo (§ 10.4). Analisi in [ANALISI-DB.md](ANALISI-DB.md), piano in [PIANO-CONSOLIDAMENTO-DB.md](PIANO-CONSOLIDAMENTO-DB.md).
> - 1.22 — anagrafica degli asset: ogni strumento (VWCE, BTC…) esiste una volta sola, con nome e simbolo obbligatori e unici insieme, e uno storico dei prezzi che vale per tutti i conti. L'asset diventa la posizione di uno strumento in un conto. Migrazioni `v5` (con l'unione dei dati esistenti) e `v6` (§ 6.2), prezzo attuale (§ 6.4), schermata Strumenti nel tab Conti (§ 7.1, § 8.7, § 8.9), editor (§ 8.9), import (§ 10.4) e prove (§ 11). Piano e decisioni in [PIANO-ANAGRAFICA-ASSET.md](PIANO-ANAGRAFICA-ASSET.md).
> - 1.21 — coerenza grafica su iPhone, iPad e Mac: componenti comuni per icone, righe e testate; titoli specifici nei dettagli; menu "+" unico; azioni uguali su tutte le righe dei movimenti; riepiloghi dei saldi e testi uniformi; elenchi `.inset` e navigazione nella toolbar della finestra su Mac; regole su colori, misure e icone (§ 7, § 8, § 9). Analisi in [ANALISI-GRAFICA.md](ANALISI-GRAFICA.md), piano e decisioni in [PIANO-GRAFICA.md](PIANO-GRAFICA.md).
> - 1.20 — trasferimento di asset tra conti: quote spostate con il loro prezzo medio di carico, senza effetti sulla liquidità e sui totali. Nuova tabella `asset_transfer` con la migrazione `v4` (§ 6.2), calcoli (§ 6.4), dettaglio asset e Storico (§ 8.3, § 8.9), export e CSV (§ 10). Piano in [PIANO-ASSET.md § 5](PIANO-ASSET.md#5-estensione-trasferimento-di-asset-tra-conti).
> - 1.19 — asset nei conti (azioni, ETF, criptovalute, materie prime): acquisto, vendita, asset già posseduti, prezzo medio di carico e profitto/perdita con il prezzo inserito a mano. Nuove tabelle `asset` e `asset_trade` con la migrazione `v3` (§ 6.2), calcoli (§ 6.4), Conti e dettaglio asset (§ 7, § 8.7, § 8.9), Storico e Home (§ 8.2, § 8.3), export e CSV (§ 10). Piano e decisioni in [PIANO-ASSET.md](PIANO-ASSET.md).
> - 1.18 — cifratura del database completata (§ 5.7): i § 5.1–5.5 descrivono ora il comportamento con la cifratura, il § 5.6 resta come storico. Licenze di terze parti nelle Impostazioni (§ 3, § 8.6). Con la cifratura, il PIN dimenticato con dati presenti permette di cancellarli e ricominciare (§ 5.2, § 5.7). Dati di un altro dispositivo: si ricomincia da zero e poi si importa un file (§ 5.7).
> - 1.17 — decisa la cifratura del database con SQLCipher, ora in sviluppo (§ 5.7), tolta dagli sviluppi futuri (§ 13). Seconda dipendenza esterna (§ 3). Piano in [PIANO-CIFRATURA.md](PIANO-CIFRATURA.md).
> - 1.16 — trasferimenti tra conti e tab Conti, tolti dagli sviluppi futuri (§ 13). Nuova tabella `transfer` con la migrazione `v2` (§ 6.2), saldi dei conti (§ 6.4), tab Conti (§ 7, § 8.7), editor e dettaglio del trasferimento (§ 8.8), Storico con trasferimenti e filtro per conto (§ 8.3), export e CSV (§ 10). Piano e decisioni in [PIANO-CONTI-TRASFERIMENTI.md](PIANO-CONTI-TRASFERIMENTI.md).
> - 1.15 — le specifiche si spostano da `README.md` a `docs/SPECIFICHE.md`; il README presenta il progetto.
> - 1.14 — decise: PIN dimenticato con dati presenti non recuperabile; backup di sistema a scelta dell'utente, inclusi di default (§ 5.5).
> - 1.13 — Sprint 7: VoiceOver e Dynamic Type, testi fissi localizzabili, scorciatoie ⌘F, ⌘1/⌘2 e ⌘N anche su iPad. Niente UI test automatici: quei percorsi si provano a mano (§ 11). La traduzione in inglese richiede ancora un passaggio (§ 9).
> - 1.12 — file di export protetto da password (§ 10.2, § 10.3, § 10.4), tolto dalle esclusioni della v1. Attenzione per la pubblicazione: l'app ora cifra dati dell'utente (§ 5.5).
> - 1.11 — Sprint 6: Impostazioni, categorie, conti, export, import e CSV. Il file importato è trattato come non attendibile (§ 10.4). Condivisione con il foglio di sistema invece di `ShareLink`.
> - 1.10 — correzioni dalla revisione del codice: attese del PIN misurate senza l'ora modificabile, date sempre gregoriane, PIN reimpostabile se non ci sono dati, biometria legata a un token nel Keychain, ultimo conto attivo protetto, nuovo tentativo di apertura del database, manifest della privacy, colori con varianti chiare e scure.
> - 1.9 — Sprint 5: Storico con Operazioni, Mesi, Anni, grafici, ricerca e filtri. Nelle split view il primo elemento di `historyPath` è la selezione.
> - 1.8 — Sprint 4: Home e dettaglio operazione. Decisa la #5: le ultime 3 operazioni sono le più recenti in assoluto.
> - 1.7 — il progetto punta all'ultima versione delle piattaforme: minimo iOS/iPadOS/macOS 27, Swift 6.4, GRDB 7.11. Niente più fallback per le versioni precedenti.
> - 1.6 — decisa la #1: Opzione A per "Nuova operazione". `AppRouter` sta in `Core`, così le feature possono usarlo senza dipendere dall'app.
> - 1.5 — Sprint 2: i protocolli dei repository stanno in `Core`. La valuta si sceglie dopo il primo sblocco, finché il database non ha i dati iniziali. Importi: scala fissa a 100 per ogni valuta.
> - 1.4 — decisa la #3: nessuna cancellazione dei dati dopo N PIN errati in v1. La scelta della valuta nell'onboarding arriva con lo strato dati (Sprint 2). Biometria: `domainState` al posto di `evaluatedPolicyDomainState`, deprecato.
> - 1.1 — la cifratura del database (SQLCipher) è rimandata a una versione futura (§ 13). L'accesso resta protetto da PIN / Face ID.
> - 1.2 — confermati SQLite + GRDB. La sincronizzazione tra dispositivi è **manuale**, tramite export e import del database dall'app (§ 10).
> - 1.3 — nome del progetto: repository `home-finances`, progetto Xcode `HomeFinances`, file di export `.homefinances`.

---

## 1. Obiettivo

App nativa per la gestione delle finanze personali. Registra entrate, uscite, trasferimenti tra conti e investimenti (asset nei conti), mostra un riepilogo mensile, il saldo di ogni conto, il valore degli investimenti e uno storico consultabile per operazione, mese e anno.

Principi guida:

- **Solo locale.** Nessun server, nessun account, nessun dato in rete.
- **Accesso protetto.** Il database è cifrato con SQLCipher e si apre solo dopo lo sblocco con PIN o Face ID / Touch ID (§ 5.7).
- **Un solo codice** per iPhone, iPad e Mac, conforme alle Human Interface Guidelines (HIG) Apple per il multipiattaforma.

---

## 2. Piattaforme e requisiti minimi

| Piattaforma | Versione minima | Note |
|---|---|---|
| iOS (iPhone) | **iOS 27** | Ultima versione: nessun fallback per le precedenti |
| iPadOS | **iPadOS 27** | Come sopra |
| macOS | **macOS 27** | App Mac nativa SwiftUI, **non** Mac Catalyst |

- Linguaggio: **Swift 6.4** (Xcode 27.2), modalità Swift 6 con strict concurrency attiva.
- Il progetto si scrive per l'ultima versione delle piattaforme: si usano direttamente le API più recenti, come Liquid Glass, senza `if #available(...)`. Quando esce una nuova versione maggiore, si aggiornano minimi e toolchain.
- Un unico target Xcode multipiattaforma ("Multiplatform App").

---

## 3. Stack tecnologico

| Livello | Tecnologia | Motivazione |
|---|---|---|
| UI | **SwiftUI** + Observation (`@Observable`) | Codice unico per le tre piattaforme |
| Database | **SQLite** (versione di sistema) | Locale, nessun server, aggregati calcolati in SQL |
| Accesso dati | **GRDB.swift** 7.12 tramite Swift Package Manager, dal fork ufficiale collegato a **SQLCipher** (`sqlcipher/GRDB.swift`, § 5.7) | Migrazioni, record tipizzati, `ValueObservation` per una UI reattiva |
| Hash del PIN | **CommonCrypto** (PBKDF2-HMAC-SHA256) | Il PIN non viene mai salvato in chiaro |
| Segreti | **Keychain Services** | Conservazione dell'hash del PIN e del contatore dei tentativi |
| Autenticazione | **LocalAuthentication** | Face ID / Touch ID |
| Grafici | **Swift Charts** | Andamenti mensili e annuali nello storico |
| Test | **Swift Testing** + DB GRDB in memoria | Test rapidi e isolati |
| Localizzazione | **String Catalogs** (`.xcstrings`) | Lingua base: italiano |

### Esclusioni motivate

- **SwiftData / Core Data:**
  - non offrono la cifratura del database, che qui serve (§ 5.7);
  - SwiftData non calcola somme e aggregati direttamente in SQL, che sono il cuore di Home e Storico.
- **Dipendenze di terze parti:** GRDB e, con la cifratura (§ 5.7), SQLCipher. Tutto il resto viene dai framework Apple.

### Alternative valutate e scartate

- **SwiftData:** avrebbe offerto la sincronizzazione iCloud quasi gratis, ma la sincronizzazione sarà manuale. Inoltre renderebbe di fatto impossibile aggiungere la cifratura in futuro e complicherebbe l'export/import del database.
- **SQLiteData (Point-Free):** il suo vantaggio principale è la sincronizzazione CloudKit, che non serve. Si usa GRDB diretto, con una dipendenza in meno.

---

## 4. Architettura del progetto

```
HomeFinances.xcodeproj
├── Config/                     ← Base.xcconfig + Local.xcconfig (Team di firma, non versionato)
├── HomeFinances/               ← target app (sottile: entry point, scene, composizione)
│   ├── HomeFinancesApp.swift
│   ├── AppRoot.swift           ← gestione blocco/sblocco + TabView
│   └── Resources/              ← Assets, Localizable.xcstrings, Info.plist
└── Packages/                   ← Swift Package locale con più target
    ├── Core/                   ← modelli di dominio, regole, formattazione importi (puro Swift)
    ├── Persistence/            ← GRDB, apertura DB centralizzata, migrazioni, repository, query aggregate
    ├── Security/               ← Keychain, PIN, biometria, AppLock
    ├── DesignSystem/           ← componenti UI condivisi (card importo, riga operazione, ecc.)
    └── Features/
        ├── Lock/               ← schermata di blocco
        ├── Home/
        ├── History/            ← Storico
        ├── Accounts/           ← Conti: saldi e trasferimenti
        ├── OperationEditor/    ← Nuova/Modifica operazione e trasferimento
        └── Settings/
```

Configurazione locale:

- Il Team di firma non è nel repository. Prima della prima build:
  1. copiare `Config/Local.example.xcconfig` in `Config/Local.xcconfig` (ignorato da git);
  2. inserire il proprio Team ID in `DEVELOPMENT_TEAM`.
- **Non scegliere il Team dall'editor Signing & Capabilities di Xcode:** lo scriverebbe in `project.pbxproj`, che è versionato.
- Il Team serve anche su Mac: il Keychain in stile iOS richiede un profilo di provisioning, altrimenti risponde `-34018`.

Regole di dipendenza:

- `Core` non dipende da nulla.
- `Persistence` e `Security` dipendono da `Core`.
- `Features` dipendono da `Core`, `DesignSystem` e dai **protocolli** dei repository, definiti in `Core`, non da GRDB direttamente.
- L'app compone le dipendenze e le inietta tramite `Environment`.

Pattern:

- View SwiftUI + modello `@Observable` per ogni schermata.
- I repository espongono `async` per le scritture e `AsyncSequence`/observation per le letture reattive.
- Nessuna logica di business nelle View.

---

## 5. Sicurezza e accesso

### 5.1 Requisito (v1)

- L'accesso ai dati è protetto da **PIN** o **Face ID / Touch ID**.
- **Il database è cifrato** con SQLCipher (§ 5.7), con la chiave protetta da PIN, Secure Enclave e biometria. In più valgono le protezioni di sistema:
  - Data Protection di iOS/iPadOS, con la classe di default;
  - FileVault su macOS, se attivo.

### 5.2 PIN

- **6 cifre**, impostato obbligatoriamente al primo avvio. È il metodo di riserva sempre disponibile.
- **Il PIN non viene mai salvato**, nemmeno come hash. Nel Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) c'è la chiave del database avvolta da una chiave derivata dal PIN (§ 5.7), con:
  - salt casuale da 16 byte (`SecRandomCopyBytes`);
  - PBKDF2-HMAC-SHA256, con almeno 600.000 iterazioni;
  - il numero di iterazioni usato, così si può aumentarlo in futuro.
- Verifica: è l'apertura AES-GCM della chiave avvolta, che rifiuta un PIN sbagliato. Prima della cifratura c'era un hash PBKDF2, confrontato in tempo costante: viene sostituito al primo sblocco con il PIN.
- Tentativi errati:

| Tentativi falliti | Effetto |
|---|---|
| 1–4 | Nessun ritardo |
| 5 | Attesa 1 minuto |
| 6 | Attesa 5 minuti |
| 7 | Attesa 15 minuti |
| ≥ 8 | Attesa 1 ora per ogni tentativo |

- Il contatore e l'attesa sono salvati nel Keychain, così non si azzerano reinstallando o cancellando le preferenze.
- L'attesa si misura col tempo dall'avvio del dispositivo, non con l'ora: cambiare data e ora non la accorcia. Dopo un riavvio ricomincia per intero.
- **PIN dimenticato:** si può reimpostare dopo il codice del dispositivo. Serve perché su iPhone il Keychain sopravvive alla disinstallazione. Con dati presenti, reimpostarlo li cancella, con le copie di sicurezza, dopo una conferma esplicita (§ 5.7): i dati non si possono recuperare, per scelta, perché chi conosce il codice del dispositivo non deve poter entrare nell'app. Cancellarli non gli rivela nulla.
- **Nessuna cancellazione automatica dei dati** dopo N tentativi in v1.
- Il tentativo viene contato **prima** della derivazione dal PIN: chiudere l'app durante la verifica non lo annulla.

### 5.3 Biometria

- Opzionale. Si attiva dopo l'impostazione del PIN, con una proposta al primo avvio e un interruttore nelle Impostazioni.
- Sblocco con `LAContext.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, ...)`.
- Lo sblocco legge dal Keychain una copia della chiave del database protetta con `.biometryCurrentSet`, invece di fidarsi del solo esito di `evaluatePolicy`: decide il Secure Enclave (§ 5.7). Prima della cifratura la voce conteneva un token casuale, sostituito dalla chiave al primo sblocco con il PIN.
- **Cambio delle impronte o dei volti registrati:** il sistema cancella la voce; la biometria viene disattivata e l'app chiede il PIN, poi propone di riattivarla.
- In Info.plist: `NSFaceIDUsageDescription` = "Usa Face ID per sbloccare i tuoi dati finanziari."

### 5.4 Ciclo di vita del blocco

Il database si apre solo dopo lo sblocco e si chiude al blocco, che cancella la chiave dalla memoria (§ 5.7). Finché l'app non è sbloccata, nessuna schermata con dati viene mostrata.

| Evento | Azione |
|---|---|
| Avvio app | Schermata di blocco |
| Sblocco riuscito | Rimozione dell'overlay, contenuto visibile |
| iOS/iPadOS: `scenePhase == .inactive` | Overlay di privacy (sfocatura + logo) per nascondere i dati nello switcher app |
| iOS/iPadOS: `scenePhase == .background` | **Blocco immediato**: overlay di blocco e chiusura di sheet e alert aperti |
| macOS: inattività | Blocco dopo **5 minuti** di inattività (configurabile: 1, 5, 15, 30 min) |
| macOS: blocco schermo / stop | Blocco immediato (notifiche `NSWorkspace` / `DistributedNotificationCenter`) |
| macOS: menu | Voce "Blocca" con scorciatoia **⌃⌘L** |

### 5.5 Dati su disco e backup

- **Posizione del file:** `Application Support/<bundle-id>/homefinances.sqlite`, con WAL attivo (`DatabasePool`).
- **iOS/iPadOS:** classe Data Protection di default (`completeUntilFirstUserAuthentication`).
- **Backup di sistema** (iCloud/Finder su iOS, Time Machine su Mac): il database è escluso di default, e l'utente può includerlo nelle Impostazioni. La cartella del database nasce esclusa alla prima apertura dell'app; una cartella che esiste già tiene la scelta fatta, e le installazioni di prima di questa regola restano incluse. Cancellare i dati (§ 5.2) non cambia la scelta. L'esclusione vale per l'intera cartella del database, comprese le copie di sicurezza, e non tocca i backup già fatti. Nei backup il database è cifrato, e la chiave non c'è: resta sul dispositivo (§ 5.7).
- **Ripristino su un nuovo dispositivo:**
  - le voci del Keychain sono `ThisDeviceOnly` e quindi non vengono ripristinate;
  - se l'app trova un database ma nessun PIN, chiede di autenticarsi con il codice del dispositivo (`.deviceOwnerAuthentication`), poi fa impostare un nuovo PIN;
  - un database cifrato non si apre con la chiave del nuovo PIN: l'app lo spiega e permette di ricominciare da zero, poi si importa un file esportato (§ 5.7).
- **Export compliance App Store:** l'app usa crittografia per avvolgere la chiave del database con il PIN e per cifrare i file di export con password (AES-GCM di CryptoKit), e con la cifratura anche per il database (SQLCipher) e per la sua chiave. `ITSAppUsesNonExemptEncryption` è impostato a `NO`, ma con la cifratura dei file **va ricontrollato al momento della pubblicazione**, secondo le regole di Apple sull'esportazione (piano della cifratura, § 4.5).

### 5.6 Predisposizione per la cifratura (storico)

Realizzata con il § 5.7; resta per spiegare come era stato preparato il codice. Per aggiungere SQLCipher in seguito senza riscrivere nulla:

- **Apertura del database centralizzata** in un solo punto (`AppDatabase.open(at:configuration:)` nel modulo `Persistence`). Nessun altro modulo crea connessioni o conosce il percorso del file.
- **Accesso ai dati solo tramite i protocolli dei repository**, mai GRDB direttamente dalle feature.
- **Nessuna funzione SQLite usata in v1 che non sia presente in SQLCipher.** SQLCipher è un fork di SQLite, quindi basta evitare estensioni caricate a runtime.
- **Migrazione prevista:**
  1. al primo avvio della versione con cifratura, si apre il file in chiaro;
  2. si esporta in un nuovo file cifrato con `sqlcipher_export`;
  3. si verifica l'integrità e si sostituisce il file in modo atomico;
  4. si elimina la copia in chiaro.

  Lo schema non cambia.
- **Il PIN potrà diventare la base della chiave**, con la gerarchia di chiavi della versione 1.0 di questo documento. Al primo sblocco dopo l'aggiornamento si migra dall'hash al wrapping della chiave.

### 5.7 Cifratura del database

Decisa il 14 novembre 2026, completata il 15 novembre 2026. Piano, motivazioni, note di sviluppo e prove manuali in [PIANO-CIFRATURA.md](PIANO-CIFRATURA.md).

- **SQLCipher** cifra l'intero file del database, con GRDB collegato a SQLCipher invece che al SQLite di sistema. Con Swift Package Manager, tramite il fork ufficiale `sqlcipher/GRDB.swift` e il pacchetto `SQLCipher.swift` di Zetetic (piano, § 3.1). La licenza di SQLCipher (BSD) e quella di GRDB (MIT) sono riportate in Impostazioni › Licenze.
- **Gerarchia delle chiavi:**
  - una **chiave del database** casuale da 256 bit, generata una volta e mai cambiata in v1;
  - avvolta con AES-256-GCM da una chiave derivata dal **PIN** (PBKDF2-HMAC-SHA256, ≥ 600.000 iterazioni, salt casuale), e poi da una chiave P-256 del **Secure Enclave**, che non lascia il dispositivo: un PIN di 6 cifre non si può provare fuori dal dispositivo;
  - una copia per la **biometria**, in una voce del Keychain con `.biometryCurrentSet`;
  - tutte le voci sono `ThisDeviceOnly`.
- **SQLCipher riceve la chiave grezza** (`PRAGMA key = "x'…'"`), senza la sua derivazione da password.
- **PIN:** la verifica è l'apertura AES-GCM della chiave, e l'hash del § 5.2 non serve più. Tentativi e attese restano quelli del § 5.2. Cambiare il PIN riavvolge la stessa chiave, senza ricifrare il database.
- **Ciclo di vita:** il database si apre solo dopo lo sblocco. Al blocco si chiude e la chiave viene cancellata dalla memoria (cambia il § 5.4).
- **Dati presenti, da bloccati:** si capiscono senza aprire il database. Conta il segno `homefinances.sqlite.seeded`, lasciato accanto dall'inserimento dei dati iniziali e dall'import.
- **Il database dell'app è sempre cifrato:** un file in chiaro al suo posto non è dell'app, non si cifra e non si apre. Si tratta come i dati di un altro dispositivo, che si possono solo cancellare.
- **Ripristino su un altro dispositivo:** non è supportato, perché la chiave non lascia il dispositivo (cambia il § 5.5). Dopo il nuovo PIN il database non si apre: l'app spiega che i dati vengono da un altro dispositivo e offre di ricominciare da zero, dopo il codice del dispositivo e una conferma esplicita. Poi si importa un file `.homefinances` esportato dal dispositivo di origine. L'import non parte direttamente da questa schermata: richiede un database aperto, e i dati illeggibili andrebbero comunque cancellati.
- **PIN dimenticato** (cambia il § 5.2): si può reimpostare anche con dati presenti, dopo il codice del dispositivo e una conferma esplicita, ma i dati e le copie di sicurezza vengono cancellati. Senza il PIN non si aprono, quindi cancellarli non rivela nulla a chi conosce il codice del dispositivo. Si cancella anche un database vuoto, che con la chiave del nuovo PIN non si aprirebbe.
- **Nessuna migrazione dei dati di prima della cifratura:** l'app non è mai stata rilasciata senza cifratura, quindi quel codice è stato tolto prima del rilascio (PIANO-CONSOLIDAMENTO-DB § 2.2). Restano descritti nel piano della cifratura come storia.
- **Export e import** (§ 10): il formato `.homefinances` è un file SQLite in chiaro. L'export passa da `sqlcipher_export` a un file in chiaro temporaneo, poi alla password facoltativa. L'import cifra il file con la chiave del dispositivo prima della sostituzione. Le copie "prima-import" sono cifrate.

---

## 6. Modello dati

### 6.1 Convenzioni

- **ID:** UUID come `TEXT` su ogni tabella, stabili anche in vista di una futura sincronizzazione.
- **Importi:** `INTEGER` in **unità minori** (centesimi), sempre positivi. Il segno dipende dal `kind`. Nell'app si usa `Decimal`. **Mai `Double`.** La scala è fissa a 100 per ogni valuta, coerente con il limite di 2 decimali dell'editor: valute con 3 decimali non sono rappresentabili in v1.
- **Quantità e prezzi degli asset:** `INTEGER` con **8 decimali** (scala 10^8), per le frazioni di criptovalute ed ETF e per i prezzi sotto il centesimo. Il controvalore di un acquisto o di una vendita è invece un importo, in centesimi.
- **Valuta:** codice ISO 4217 (`EUR`). **In v1 una sola valuta per tutta l'app**, scelta al primo avvio (default dalla `Locale`) **[DA CONFERMARE]**. Lo schema salva comunque la valuta per non precludere il multi-valuta.
- **Data dell'operazione:** **data di calendario** gregoriana `TEXT` `YYYY-MM-DD`, senza fuso orario, così un'operazione non cambia mese viaggiando. Resta gregoriana anche se il dispositivo usa un altro calendario.
- **Timestamp tecnici** (`created_at`, `updated_at`): `TEXT` ISO 8601 in UTC.
- **Cancellazioni:** fisiche in v1. Categorie e conti si **archiviano** invece di essere cancellati, se hanno operazioni collegate. Per i conti contano anche i trasferimenti e gli asset. Un asset con movimenti si archivia.

### 6.2 Schema (migrazioni `v1` e `v2`)

```sql
CREATE TABLE account (
    id               TEXT PRIMARY KEY NOT NULL,
    name             TEXT NOT NULL,
    currency         TEXT NOT NULL,
    initial_balance  INTEGER NOT NULL DEFAULT 0,
    is_archived      INTEGER NOT NULL DEFAULT 0,
    sort_order       INTEGER NOT NULL DEFAULT 0,
    created_at       TEXT NOT NULL,
    updated_at       TEXT NOT NULL,
    UNIQUE (name COLLATE NOCASE)
);
-- Migrazione v2 (MIGLIORIE-GRAFICHE C3):
-- ALTER TABLE account ADD COLUMN kind TEXT NOT NULL DEFAULT 'checking'
--     CHECK (kind IN ('checking','savings','cash','card','broker','other'));
-- ALTER TABLE account ADD COLUMN color TEXT NOT NULL DEFAULT 'blue';

CREATE TABLE category (
    id           TEXT PRIMARY KEY NOT NULL,
    name         TEXT NOT NULL,
    kind         TEXT NOT NULL CHECK (kind IN ('income','expense')),
    symbol       TEXT NOT NULL,
    color        TEXT NOT NULL,
    is_archived  INTEGER NOT NULL DEFAULT 0,
    sort_order   INTEGER NOT NULL DEFAULT 0,
    created_at   TEXT NOT NULL,
    updated_at   TEXT NOT NULL,
    UNIQUE (name COLLATE NOCASE, kind)
);

CREATE TABLE operation (
    id           TEXT PRIMARY KEY NOT NULL,
    kind         TEXT NOT NULL CHECK (kind IN ('income','expense')),
    amount       INTEGER NOT NULL CHECK (amount > 0),
    currency     TEXT NOT NULL,
    date         TEXT NOT NULL CHECK (date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    account_id   TEXT NOT NULL REFERENCES account(id) ON DELETE RESTRICT,
    category_id  TEXT NOT NULL REFERENCES category(id) ON DELETE RESTRICT,
    note         TEXT,
    created_at   TEXT NOT NULL,
    updated_at   TEXT NOT NULL
);

CREATE INDEX idx_operation_date     ON operation(date DESC, created_at DESC);
CREATE INDEX idx_operation_category ON operation(category_id);
-- Di copertura: i saldi per conto si sommano leggendo solo l'indice.
CREATE INDEX idx_operation_balance  ON operation(account_id, kind, amount);

CREATE TABLE app_metadata (
    key    TEXT PRIMARY KEY NOT NULL,
    value  TEXT NOT NULL
);

-- Trasferimenti tra conti: non sono entrate né uscite, quindi una tabella propria.
CREATE TABLE transfer (
    id               TEXT PRIMARY KEY NOT NULL,
    amount           INTEGER NOT NULL CHECK (amount > 0),
    currency         TEXT NOT NULL,
    date             TEXT NOT NULL CHECK (date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    from_account_id  TEXT NOT NULL REFERENCES account(id) ON DELETE RESTRICT,
    to_account_id    TEXT NOT NULL REFERENCES account(id) ON DELETE RESTRICT,
    note             TEXT,
    created_at       TEXT NOT NULL,
    updated_at       TEXT NOT NULL,
    CHECK (from_account_id <> to_account_id)
);

CREATE INDEX idx_transfer_date ON transfer(date DESC, created_at DESC);
CREATE INDEX idx_transfer_from ON transfer(from_account_id);
CREATE INDEX idx_transfer_to   ON transfer(to_account_id);

-- Anagrafica degli strumenti (PIANO-ANAGRAFICA-ASSET.md): nome e simbolo obbligatori e unici insieme.
CREATE TABLE instrument (
    id           TEXT PRIMARY KEY NOT NULL,
    name         TEXT NOT NULL,
    symbol       TEXT NOT NULL,
    kind         TEXT NOT NULL CHECK (kind IN ('stock','etf','bond','crypto','commodity','other')),
    currency     TEXT NOT NULL,
    is_archived  INTEGER NOT NULL DEFAULT 0,
    created_at   TEXT NOT NULL,
    updated_at   TEXT NOT NULL,
    UNIQUE (symbol COLLATE NOCASE, name COLLATE NOCASE)
);

-- Storico dei prezzi: uno per giorno; quantità e prezzi con 8 decimali, importi in centesimi.
CREATE TABLE instrument_price (
    instrument_id  TEXT NOT NULL REFERENCES instrument(id) ON DELETE CASCADE,
    date           TEXT NOT NULL CHECK (date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    price          INTEGER NOT NULL CHECK (price >= 0),
    source         TEXT NOT NULL CHECK (source IN ('manual','trade')),
    updated_at     TEXT NOT NULL,
    PRIMARY KEY (instrument_id, date)
);

-- La posizione di uno strumento in un conto: al massimo una per conto.
CREATE TABLE asset (
    id             TEXT PRIMARY KEY NOT NULL,
    account_id     TEXT NOT NULL REFERENCES account(id) ON DELETE RESTRICT,
    instrument_id  TEXT NOT NULL REFERENCES instrument(id) ON DELETE RESTRICT,
    is_archived    INTEGER NOT NULL DEFAULT 0,
    sort_order     INTEGER NOT NULL DEFAULT 0,
    created_at     TEXT NOT NULL,
    updated_at     TEXT NOT NULL,
    UNIQUE (account_id, instrument_id)
);

CREATE INDEX idx_asset_instrument ON asset(instrument_id);

CREATE TABLE asset_trade (
    id          TEXT PRIMARY KEY NOT NULL,
    asset_id    TEXT NOT NULL REFERENCES asset(id) ON DELETE RESTRICT,
    kind        TEXT NOT NULL CHECK (kind IN ('buy','sell','opening')),
    quantity    INTEGER NOT NULL CHECK (quantity > 0),
    amount      INTEGER NOT NULL CHECK (amount > 0),
    date        TEXT NOT NULL CHECK (date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    note        TEXT,
    created_at  TEXT NOT NULL,
    updated_at  TEXT NOT NULL
);

CREATE INDEX idx_asset_trade_asset ON asset_trade(asset_id, date, created_at);
CREATE INDEX idx_asset_trade_date  ON asset_trade(date DESC, created_at DESC);

-- Trasferimenti di quote tra conti: il costo che si sposta non si salva, si ricava dai movimenti.
CREATE TABLE asset_transfer (
    id             TEXT PRIMARY KEY NOT NULL,
    from_asset_id  TEXT NOT NULL REFERENCES asset(id) ON DELETE RESTRICT,
    to_asset_id    TEXT NOT NULL REFERENCES asset(id) ON DELETE RESTRICT,
    quantity       INTEGER NOT NULL CHECK (quantity > 0),
    date           TEXT NOT NULL CHECK (date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    note           TEXT,
    created_at     TEXT NOT NULL,
    updated_at     TEXT NOT NULL,
    CHECK (from_asset_id <> to_asset_id)
);

CREATE INDEX idx_asset_transfer_from ON asset_transfer(from_asset_id);
CREATE INDEX idx_asset_transfer_to   ON asset_transfer(to_asset_id);
CREATE INDEX idx_asset_transfer_date ON asset_transfer(date DESC, created_at DESC);
```

- `last_modified_at` e `last_modified_by` sono aggiornati dal repository nella **stessa transazione** di ogni scrittura, compresa quella su `transfer`.
- **Una migrazione rilasciata non si modifica mai:** i cambiamenti arrivano con una migrazione nuova. L'unica eccezione è stata il consolidamento prima del primo rilascio, quando le migrazioni dello sviluppo (`v1`–`v6`) sono diventate questa sola, perché nessuno aveva ancora dati ([PIANO-CONSOLIDAMENTO-DB.md](PIANO-CONSOLIDAMENTO-DB.md)).
- **Prima di applicare migrazioni** a un database esistente si fa una copia cifrata con la stessa chiave, nella cartella `MigrationBackups` accanto al database (le ultime due). Se la copia non riesce il database non si apre e si riprova: mai una migrazione senza copia.
- **Nomi unici:** due conti non possono avere lo stesso nome, né due categorie dello stesso tipo, senza distinguere maiuscole e minuscole. Lo garantisce lo schema; il repository lo controlla prima, per un messaggio chiaro.
- **Date** sempre `AAAA-MM-GG`, controllate dallo schema.
- **Trasferimenti:** tabella propria invece di un tipo nuovo in `operation`, così non serve una categoria finta e gli aggregati di entrate e uscite non cambiano. La valuta è quella del conto di origine; il repository verifica che coincida con quella di destinazione.
- **Strumenti e posizioni:** lo strumento è uno solo per tutta l'app; l'asset è la sua posizione in un conto, al massimo una per conto. Nome e simbolo sono obbligatori e, insieme, unici senza distinguere maiuscole e minuscole: un nuovo asset con nome e simbolo già presenti usa lo strumento esistente, e anche la posizione se il conto ce l'ha. Uno strumento usato si archivia invece di cancellarsi.
- **Asset:** ogni posizione ha i suoi movimenti e il suo prezzo medio. `asset_trade` registra acquisti (`buy`), vendite (`sell`) e carichi di asset già posseduti (`opening`), che non toccano la liquidità. Il prezzo unitario di un movimento non si salva: è controvalore ÷ quantità. Il repository verifica, nella stessa transazione della scrittura, che un acquisto non superi la liquidità del conto e che nessuna vendita superi la quantità posseduta in quel momento, anche dopo la modifica o l'eliminazione di un movimento passato.
- **Trasferimenti di asset:** spostano quote verso la posizione dello stesso strumento in un altro conto con la stessa valuta, creata nella stessa transazione se non c'è. Il costo che si sposta non si salva: si ricava ripercorrendo i movimenti. Gli stessi controlli delle vendite valgono per le uscite verso un altro conto, e un asset con trasferimenti si archivia invece di cancellarsi.

- `PRAGMA foreign_keys = ON` all'apertura (GRDB lo attiva di default).
- **Coerenza tipo/categoria:** `operation.kind` deve coincidere con `category.kind`. Lo verifica il repository, con un test dedicato.
- **Tipo e colore del conto** (migrazione `v2`, MIGLIORIE-GRAFICHE C3): Corrente (`checking`), Risparmio (`savings`), Contanti (`cash`), Carta (`card`), Broker (`broker`), Altro (`other`). Il tipo dà l'icona; il colore si sceglie dalla stessa tavolozza delle categorie e parte da quello del tipo (blu, verde, menta, viola, arancione, grigio). La migrazione fa Broker i conti con almeno un asset, anche chiuso o archiviato, e Corrente gli altri, con il colore del tipo.
- **Dati iniziali al primo avvio:**
  - un conto "Conto principale", corrente;
  - categorie di default:
    - uscite: Casa, Spesa, Trasporti, Ristoranti, Salute, Svago, Abbonamenti, Altro;
    - entrate: Stipendio, Rimborsi, Regali, Altro.
  - nessuna uscita nel verde delle entrate (Spesa è gialla) e i due "Altro" di colori diversi (grigio tra le uscite, menta tra le entrate; MIGLIORIE-GRAFICHE S5). Vale solo per i database nuovi.

### 6.3 Query aggregate richieste

| Query | Uso |
|---|---|
| Somma entrate e uscite per un mese (`date BETWEEN 'YYYY-MM-01' AND 'YYYY-MM-31'`) | Home, Storico › Mesi |
| Ultime N operazioni (ordinate per `date DESC, created_at DESC`) | Home (N = 3) |
| Totali raggruppati per mese (`substr(date,1,7)`) | Storico › Mesi |
| Totali raggruppati per anno (`substr(date,1,4)`) | Storico › Anni |
| Movimenti (operazioni e trasferimenti, `UNION ALL`) di un periodo, con ricerca e filtri | Storico › Operazioni, Home, dettaglio conto |
| Saldo di ogni conto e saldo totale | Conti |
| Liquidità, valore degli asset e patrimonio di ogni conto, e totali | Conti |
| Posizione di ogni asset: quantità, costo di carico, realizzato | Dettaglio conto, dettaglio asset |

Tutte esposte come `ValueObservation`: la UI si aggiorna da sola dopo ogni inserimento, modifica o eliminazione.

### 6.4 Regole di calcolo

- **Entrate del mese** = somma `amount` con `kind = 'income'` nel mese, più le **vendite** di asset.
- **Uscite del mese** = somma `amount` con `kind = 'expense'` nel mese, più gli **acquisti** di asset.
- Acquisti e vendite contano per l'intero controvalore: vendere un ETF da 10.000 € è un'entrata di 10.000 €, non solo del guadagno. I carichi di asset già posseduti non contano.
- **Saldo del mese** = Entrate − Uscite. Positivo in colore neutro/verde, negativo in rosso. Il segno è sempre esplicito.
- **I trasferimenti non contano** in entrate, uscite e saldo del mese, né nei grafici: spostare soldi tra i propri conti non è guadagnare né spendere.
- **Saldo di un conto (liquidità)** = `initial_balance` + entrate − uscite + trasferimenti ricevuti − trasferimenti inviati − acquisti + vendite. Contano tutti i movimenti, anche quelli con data futura. I carichi di asset già posseduti non contano.
- **Posizione di un asset**, con il **metodo del costo medio**, ripercorrendo i movimenti per data e creazione:
  - acquisto o carico: quantità + q, costo di carico + controvalore;
  - vendita: quantità − q, costo di carico − PMC × q, realizzato + controvalore − PMC × q; il prezzo medio di chi resta non cambia;
  - a quantità zero il costo di carico si azzera;
  - trasferimento verso un altro conto: quantità − q e costo − costo × q ÷ quantità nell'origine, senza realizzato; quantità + q e costo + quel costo nella destinazione. Il prezzo medio si conserva;
  - con i trasferimenti gli asset si ripercorrono tutti insieme, in ordine di data, creazione e id.
- **Prezzo medio di carico (PMC)** = costo di carico ÷ quantità.
- **Prezzo attuale di uno strumento** = l'ultimo dello storico per data, uguale per tutti i conti. Un acquisto o una vendita registra il proprio prezzo per quel giorno (l'ultimo movimento del giorno, di qualunque conto); un prezzo inserito a mano nello stesso giorno ha la precedenza. Modificando o eliminando il movimento il suo prezzo segue; un prezzo manuale si può togliere. I carichi di asset già posseduti non sono un prezzo.
- **Valore di uno strumento su tutti i conti** = somma delle quote × prezzo attuale; il costo di carico è la somma di quelli delle posizioni.
- **Valore di un asset** = quantità × prezzo attuale. Senza prezzo attuale vale il costo di carico, con l'indicazione "prezzo da inserire", e resta fuori dal profitto/perdita.
- **Profitto o perdita non realizzati** = valore − costo di carico, anche in percentuale sul costo di carico.
- **Patrimonio di un conto** = liquidità + valore degli asset. **Patrimonio totale** = somma su tutti i conti, archiviati compresi.
- **Saldo totale** = somma dei saldi di tutti i conti, archiviati compresi.
- **Mese corrente:** definito dal calendario e dal fuso orario correnti del dispositivo.
- **Formattazione:** `Decimal.FormatStyle.Currency` con la `Locale` dell'utente.

---

## 7. Navigazione

### 7.1 Mappa

```
App
├── Blocco (overlay sopra tutto, non fa parte della navigazione)
│     Face ID / Touch ID → in alternativa PIN
│
└── TabView (.sidebarAdaptable)
     ├── Accessorio della tab bar (iPhone): "Nuovo movimento" → sheet Inserimento rapido
     │
     ├── Tab "Home"            (SF Symbol: house)
     │    ├── Riepilogo del mese: Saldo · barra · Entrate · Uscite · confronto con la media
     │    ├── Spese per categoria → movimenti della categoria (tab Storico)
     │    │                       → "Tutte": Statistiche del mese (tab Storico)
     │    ├── Ultimi 2 movimenti → Dettaglio operazione
     │    │                     → "Vedi tutti": tab Storico
     │    └── Toolbar: mese ▾ · Impostazioni (solo iOS/iPadOS)
     │
     ├── Tab "Storico"         (SF Symbol: list.bullet.rectangle)
     │    ├── Picker a segmenti: Operazioni | Mesi | Anni | Statistiche
     │    ├── Operazioni → Dettaglio operazione
     │    ├── Mesi → Operazioni del mese → Dettaglio
     │    ├── Anni → Mesi dell'anno → Operazioni del mese → Dettaglio
     │    └── Statistiche → movimenti di una categoria nel periodo → Dettaglio
     │
     ├── Tab "Conti"           (SF Symbol: building.columns)
     │    ├── Card: Patrimonio totale (liquidità e investimenti)
     │    ├── Conti attivi con liquidità e asset → Dettaglio conto
     │    │      ├── Asset → Dettaglio asset → Movimenti dell'asset
     │    │      ├── Ultimi 10 movimenti per mese, con filtri → Dettaglio
     │    │      ├── "Mostra tutti" → Movimenti del conto (stack di Conti) → Dettaglio
     │    │      └── iPhone: Trasferisci · "…" (asset); iPad e Mac: "+" con anche gli asset
     │    ├── Strumenti → Dettaglio strumento → Posizioni nei conti → Dettaglio asset
     │    ├── Conti archiviati con saldo diverso da zero
     │    └── Toolbar: Gestisci conti · "+"
     │
     └── Editor operazione / trasferimento / acquisto e vendita (sheet modale, aperto da più punti)
```

L'ordine dei tab è Home · Storico · Conti.

### 7.2 Pulsante "Nuova operazione"

Le HIG riservano la tab bar alla **navigazione tra sezioni**, non alle azioni. Due opzioni:

- **Opzione A — conforme alle HIG (scelta)**
  - Tab bar con le sole sezioni: Home e Storico, poi Conti dalla 1.16.
  - **Con la tab bar in basso** (iPhone, iPad stretto): **"Nuovo movimento"** nell'accessorio della tab bar (`tabViewBottomAccessory`, `NewItemAccessory`), visibile da ogni tab e raggiungibile col pollice (MIGLIORIE-GRAFICHE G1). Un tocco apre l'inserimento rapido (§ 8.5); la pressione prolungata propone **Nuova entrata** · **Nuova uscita** · **Nuovo trasferimento**. Le toolbar non ripetono il "+".
  - **Con la sidebar** (iPad a tutto schermo) e su Mac: pulsante "+" (`plus`) come `ToolbarItem(placement: .primaryAction)` in Home, Storico e Conti (`NewItemToolbarItem`). È un menu (`NewItemMenu`), uguale ovunque: **Nuova operazione** · **Nuovo trasferimento**.
  - Nel dettaglio di un conto attivo il menu "+" c'è sempre, con anche **Compra asset** · **Aggiungi asset posseduto**, che partono da quel conto.
- **Opzione B — "+" al centro della tab bar (richiesta originale, scartata)**
  - Tab centrale "finto" con icona `plus.circle.fill`. Alla selezione si apre lo sheet e si torna al tab precedente.
  - **Solo su iPhone** (size class compatta). Su iPad e Mac si applica comunque l'Opzione A, perché una voce-azione in sidebar non è accettabile.
  - Ordine dei tab: Home · [+] · Storico.

In entrambi i casi su Mac c'è la voce di menu **File › Nuova operazione** con **⌘N** (`CommandGroup(replacing: .newItem)`).

Il trasferimento sta nello stesso menu "+": dal dettaglio di un conto parte già da quel conto. Su Mac c'è anche **File › Nuovo trasferimento** con **⇧⌘N**. "+" vuol dire sempre "crea" (PIANO-GRAFICA § 2.2).

### 7.3 Implementazione della navigazione

- **Router di app** `@Observable AppRouter`, definito in `Core` e iniettato nell'`Environment`:
  - `selectedTab: AppTab` (`.home`, `.history`, `.accounts`);
  - `editor: EditorRequest?`, con `EditorRequest` = `.new(kind: OperationKind?)`, `.edit(OperationID)`, `.newTransfer(from: AccountID?)` oppure `.editTransfer(TransferID)`;
  - `historyPath: [HistoryRoute]`;
  - `accountsPath: [AccountsRoute]`.
- `HistoryRoute`: `.operation(OperationID)`, `.transfer(TransferID)`, `.month(YearMonth)`, `.year(Int)`.
- `AccountsRoute`: `.account(AccountID)`, `.movements(AccountID, MovementKind?)` (tutti i movimenti del conto, C1), `.operation(OperationID)`, `.transfer(TransferID)`.
- `DataTransferRequest` indica export e import del database (§ 10), per non confonderlo con i trasferimenti tra conti.
- **Movimenti a pagine** (`MovementPager`, in Core): filtri, ricerca e pagine, in comune tra lo Storico e i movimenti di un conto. Nessuno dei due conosce il percorso dell'altro.
- **Lo sheet dell'editor è presentato dalla radice**, una sola volta, così ogni punto dell'app lo apre impostando `router.editor`.
- **"Vedi tutti"** in Home: `selectedTab = .history`, segmento Operazioni, `historyPath = []`.
- **Storico:**
  - compatto (iPhone): `NavigationStack(path:)`;
  - regolare: su iPad `NavigationSplitView`, con l'elenco in una colonna e il dettaglio nella colonna `detail`; su Mac due colonne affiancate a mano, ridimensionabili, perché la split view annidata nella sidebar dell'app sposta il dettaglio. In entrambi i casi il primo elemento di `historyPath` è la riga selezionata. Su iPad il resto è lo stack del dettaglio; su Mac il dettaglio mostra direttamente l'ultimo elemento: il suo titolo e il tasto indietro (⌘[) stanno nella toolbar della finestra, senza una barra propria.
- **Conti:** stesso schema dello Storico. Stack su iPhone, `NavigationSplitView` su iPad, due colonne affiancate su Mac.
- **Stato ripristinabile:** tab selezionato e segmento dello Storico salvati con `@SceneStorage`. Al ritorno dal blocco l'utente ritrova la stessa posizione, ma il dettaglio viene ricaricato dal DB.

### 7.4 Adattamento per piattaforma

| | iPhone | iPad | Mac |
|---|---|---|---|
| Navigazione principale | Tab bar in basso | Tab bar in alto, comprimibile in sidebar | `NavigationSplitView` (MIGLIORIE-GRAFICHE M1): sidebar con Riepilogo, Movimenti, Statistiche, i conti con il saldo, gli archiviati con un saldo (richiudibili), Strumenti, e il patrimonio in fondo; al centro la voce scelta. "Gestisci conti…" dal menu contestuale di un conto |
| Storico | Stack: elenco → dettaglio | `NavigationSplitView` | Movimenti (M2): una tabella di un mese alla volta con l'inspector a destra. Niente segmenti: le Statistiche sono una voce della sidebar, e i totali per mese e per anno stanno nella loro vista Anno (M6, § 8.10) |
| Conti | Stack: elenco → dettaglio conto | `NavigationSplitView` | Il conto scelto nella sidebar al centro come estratto conto, con l'inspector (M5, § 8.7); le pagine che apre si sfogliano con le frecce ‹ › (⌘[ ⌘]) |
| Editor | Sheet `.large` | Sheet `.formSheet` | Sheet sulla finestra, di due sole misure minime: modulo (460 × 560) e modulo breve (420 × 320) |
| Impostazioni | Ingranaggio in toolbar Home → sheet | In fondo alla sidebar → sheet; con la tab bar stretta l'ingranaggio nella Home come su iPhone | Scena `Settings` (⌘,) con i riquadri a schede, senza navigazione (MIGLIORIE-GRAFICHE M3, § 8.6) |
| Blocco | Overlay a tutto schermo | Overlay a tutto schermo | Overlay sulla finestra + ⌃⌘L |
| Scorciatoie | — | Tastiera esterna: ⌘N, ⇧⌘N, ⌘F, ⌘1/⌘2/⌘3 | ⌘N nuova operazione, ⇧⌘N nuovo trasferimento, ⌘F cerca, ⌘1/⌘2/⌘3 cambia sezione, ⌫ elimina selezione, ⇧⌘E esporta DB, ⇧⌘I importa DB |
| Multi-finestra | No | No in v1 | Una sola finestra principale in v1 (`Window`, non `WindowGroup`) **[DA CONFERMARE]** |

---

## 8. Schermate

### 8.1 Blocco / Sblocco

**Primo avvio (onboarding, 3 passi):**
1. Benvenuto con una spiegazione breve su privacy e dati solo locali.
2. Impostazione del PIN a 6 cifre (inserimento + conferma).
3. Proposta di attivare Face ID / Touch ID (Attiva / Non ora).
4. Scelta della valuta, dopo lo sblocco, che inserisce i dati iniziali.

Il database viene aperto e migrato all'avvio. Il passo della valuta compare finché il database non ha i dati iniziali: se l'app viene chiusa a metà onboarding, viene riproposto al riavvio dopo lo sblocco con il PIN già scelto.

**Avvii successivi:**
- Se la biometria è attiva, il prompt biometrico parte **automaticamente** quando appare la schermata.
- Tastierino numerico PIN: 6 indicatori a pallino e pulsante "Usa Face ID" per ritentare. Il tasto Cancella compare, anche per VoiceOver, solo con almeno una cifra.
- **Sul Mac** (MIGLIORIE-GRAFICHE M4) niente tastierino: i 6 pallini, "Digita il PIN con la tastiera" e sotto il pulsante Touch ID. Lo stesso nella creazione e nel cambio del PIN.
- Errore: animazione di scossa dei pallini + feedback aptico di errore, e un annuncio VoiceOver ("PIN errato", o "Troppi tentativi errati. Riprova tra X minuti").
- Durante l'attesa per i troppi tentativi: messaggio "Riprova tra X minuti" e tastierino disabilitato. Il conto alla rovescia si aggiorna ogni secondo solo durante l'attesa.
- Nessun dato finanziario visibile prima dello sblocco.

### 8.2 Home

**Titolo:** "Home", grande ma fisso nella barra su iOS (§ 9).

**Contenuto, dall'alto verso il basso** (MIGLIORIE-GRAFICHE G2):

1. **Riepilogo del mese** (con acquisti e vendite di asset, § 6.4):
   - "Saldo di ottobre" in grande, rosso se negativo;
   - una barra con la parte delle entrate andata in uscite (rossa) e quella che resta (verde), tutta rossa se si è speso di più;
   - entrate (verde) e uscite (rosso) affiancate;
   - una riga con la variazione delle spese sulla media degli ultimi 3 mesi, per esempio "↓ 8% rispetto alla media degli ultimi 3 mesi" ([CONFRONTO-MEDIA.md](CONFRONTO-MEDIA.md)). Toccandola si apre la spiegazione con i mesi usati e la loro media.
2. **Spese per categoria:** le categorie più alte con una barra relativa alla più alta, poi "Altre N categorie"; "Tutte" apre le Statistiche del mese. Regole in [HOME-CATEGORIE.md](HOME-CATEGORIE.md).
3. **Ultimi movimenti:**
   - i **2 più recenti in assoluto**, non filtrati per il mese selezionato, trasferimenti e acquisti e vendite di asset compresi;
   - riga: icona categoria, nome categoria, nota troncata, data relativa ("Oggi", "Ieri", "12 ott"), importo con segno;
   - tap sulla riga → dettaglio operazione (push nel tab Home);
   - link "Vedi tutti" → tab Storico.
4. **Patrimonio, solo sul Mac** (MIGLIORIE-GRAFICHE C2), che non ha una pagina Conti: lo stesso riquadro di Conti (§ 8.7) con l'andamento degli ultimi 12 mesi e gli assi. Un clic sul patrimonio in fondo alla sidebar apre il Riepilogo e scorre fino a qui.
5. **Stato vuoto:** senza movimenti compare `ContentUnavailableView` con il messaggio "Nessun movimento" e il pulsante "Nuova operazione". Lo stesso messaggio vale per gli elenchi vuoti dello Storico.

**Toolbar:** il mese come pulsante con menu ("Ottobre 2026 ▾": mese corrente, precedente, successivo, ultimi 12 mesi; niente mesi futuri) · "+" dove non c'è l'accessorio della tab bar (§ 7.2) · ingranaggio Impostazioni (iOS/iPadOS). Non c'è più l'aggiunta rapida Entrata/Uscita nell'elenco: l'aggiunta sta nell'accessorio della tab bar.

### 8.3 Storico

**Toolbar:** titolo "Storico" + `Picker` a segmenti **Operazioni | Mesi | Anni | Statistiche** (default: Operazioni). Il segmento Statistiche (§ 8.10) parte dal mese corrente (MIGLIORIE-GRAFICHE S1). Anche le viste di un mese e di un anno hanno il pulsante **Statistiche**, che parte da quel periodo. Su iOS il titolo è grande ma fisso nella barra (`.inlineLarge`): con il selettore e la ricerca fissati sotto, un titolo che si comprime si alternava con quello piccolo nel rimbalzo in cima.

**Segmento Operazioni:**
- elenco di tutte le operazioni e dei trasferimenti, raggruppati per giorno con intestazioni ("Oggi", "Ieri", "Lunedì 26 ottobre") e a destra il **totale netto del giorno** (MIGLIORIE-GRAFICHE G4): entrate − uscite delle righe con i filtri attivi, acquisti e vendite di asset compresi; i trasferimenti solo con il filtro per conto, con il segno visto dal conto. Con i soli trasferimenti e nessun conto non c'è totale. Il totale viene da una lettura raggruppata per giorno con gli stessi filtri, quindi è completo anche se il giorno continua nella pagina dopo;
- `.searchable`: ricerca su nota, nome della categoria e nome del conto (per un trasferimento, dei due conti), nome e simbolo dell'asset. Parte 300 ms dopo l'ultima lettera, non a ogni lettera: scorre tutti i movimenti (ANALISI-DB § 4.1);
- campo di ricerca sempre in vista sotto il selettore dei segmenti (G4);
- **filtri** (G4): **Tipo** (Tutte/Entrate/Uscite/Trasferimenti/Investimenti), **Categoria** (non con trasferimenti e investimenti), **Conto** (con più di un conto) e **Periodo**: Tutti, gli ultimi 4 mesi, "Scegli mese…" e "Scegli anno…" tra tutti i mesi e gli anni con movimenti. In "Operazioni del mese" il periodo è quello della vista e il filtro Periodo non c'è;
  - su iPhone e iPad nel menu **Filtri** della toolbar: una riga per filtro, con l'icona e sotto il valore scelto ("Categoria · Tutte"), che apre le sue scelte (le categorie con il loro simbolo, i conti con l'icona del tipo); in fondo "Togli i filtri". Sul pulsante, accanto all'icona, il numero dei filtri attivi.. Nessuna etichetta dei filtri sopra l'elenco: i filtri attivi si vedono dal numero sul pulsante e dai valori nel menu;
  - sul Mac, nei movimenti di una categoria, come pillole in cima all'elenco: spenta la pillola mostra il nome con la freccia ("Categoria ▾"); accesa è piena, con il valore e la ✕ ("Luglio 2026 ✕"). Il titolo segue categoria e periodo scelti;
  - una categoria scelta esclude trasferimenti e investimenti, che non ne hanno;
  - "Investimenti" mostra acquisti, vendite e trasferimenti di asset; un trasferimento non ha importo né effetto sui totali, e con il filtro per conto compare per entrambi i conti; i carichi di asset già posseduti non sono movimenti di liquidità e compaiono solo nel dettaglio dell'asset;
  - il filtro per conto mostra i trasferimenti in cui il conto è origine o destinazione, con "−" se escono da quel conto e "+" se ci entrano. Senza filtro un trasferimento non ha segno;
  - il filtro per conto attivo si vede nel menu Filtri, o sul Mac nella sua pillola, chiudibile con la ✕;
- swipe a sinistra → **Elimina**, con conferma;
- swipe a destra → **Modifica**;
- menu contestuale con le stesse azioni (pressione prolungata su iPhone e iPad, clic secondario su Mac); su Mac anche selezione con tastiera e ⌫ per eliminare;
- le stesse azioni valgono per i movimenti in Home, nel dettaglio di un conto e nel dettaglio di un asset (`movementActions`, PIANO-GRAFICA § 2.5). Se l'eliminazione non riesce, un avviso dice perché: per esempio che una vendita successiva supererebbe le quote possedute;
- caricamento a pagine per elenchi lunghi, ad esempio 100 righe per volta.

**Segmento Mesi:**
- in testa: grafico Swift Charts a barre, entrate e uscite affiancate per gli ultimi 12 mesi;
- elenco dei mesi con almeno un'operazione, dal più recente;
- riga: "Ottobre 2026", entrate, uscite, saldo;
- tap → **Operazioni del mese**: stessa vista del segmento Operazioni filtrata sul mese, con un riepilogo in testa. L'elenco mostra anche i trasferimenti del mese, il riepilogo no.

**Segmento Anni:**
- in testa: grafico a barre del saldo per anno;
- elenco degli anni con almeno un'operazione;
- riga: "2026", entrate, uscite, saldo;
- tap → **Mesi dell'anno** (stesso formato del segmento Mesi, limitato a quell'anno) → Operazioni del mese.

**Sul Mac** (MIGLIORIE-GRAFICHE M2) il segmento Operazioni è una tabella (`MacMovementsView`):
- un mese alla volta, con ‹ ›, il menu del mese e i totali del mese sopra (entrate, uscite, saldo); i filtri a pillola Tutti, Entrate, Uscite, Trasferimenti;
- colonne Data, Descrizione, Categoria, Conto, Importo, ordinabili con un clic sull'intestazione e ridimensionabili; importi allineati a destra con cifre a larghezza fissa;
- ricerca nella toolbar: scrivendo cerca in tutti i periodi, con la data completa e sopra il numero di risultati, le entrate e le uscite di tutti i risultati; l'ambito "Solo <mese>" la riporta al mese aperto. Cancellandola si torna al mese. I risultati arrivano a pagine;
- doppio clic modifica in un foglio, ⌫ elimina, il menu contestuale ha Modifica…, Esporta in CSV… ed Elimina; con più righe selezionate si eliminano (una sola conferma) o si esportano insieme;
- inspector a destra, aperto la prima volta e poi come lo si lascia: il dettaglio del movimento scelto, con testata compatta e Modifica… ed Elimina in fondo; con più righe, quante sono, entrate, uscite ed "Elimina N movimenti…"; senza selezione, "Nessuna selezione".

**Movimenti di una categoria** (MIGLIORIE-GRAFICHE S3): da una riga delle Statistiche, o da una categoria in Home. Le righe "Acquisti di asset" e "Vendite di asset" aprono allo stesso modo i soli acquisti o le sole vendite (`MovementQuery.assetTradeKind`). È la vista del segmento Operazioni filtrata sulla categoria e su un mese o un anno, con titolo "Spesa · Dicembre 2026" e senza riepilogo in testa.

### 8.4 Dettaglio operazione

- Titolo: "Entrata" o "Uscita".
- In alto, grande: importo con segno e colore, poi categoria con icona.
- Campi: data (formato esteso), conto, nota, data di creazione e di ultima modifica (in piccolo).
- Toolbar:
  - **Modifica** → editor in modalità modifica;
  - **Elimina** (rosso, con conferma `confirmationDialog`) → torna indietro.

### 8.5 Editor operazione (nuova / modifica)

**Presentazione:** sheet con `NavigationStack` e `Form`.

**Toolbar:**
- **Annulla** (sinistra);
- **Salva** (destra, `.confirmationAction`), disabilitato finché il modulo non è valido.

**Titolo:** "Nuova operazione" / "Modifica operazione".

**Campi, in ordine:**

| Campo | Controllo | Default | Validazione |
|---|---|---|---|
| Tipo | `Picker` a segmenti Uscita / Entrata | Uscita, oppure quello scelto dal menu di "Nuovo movimento" | Obbligatorio |
| Importo | Campo grande, tastierino decimale, **nessun focus automatico**: la tastiera si apre solo toccando il campo | Vuoto | > 0, al massimo 2 decimali |
| Categoria | Griglia o elenco di icone filtrato per tipo | Ultima usata per quel tipo | Obbligatoria, coerente col tipo |
| Data | `DatePicker` (solo data); anche sul Mac, per coerenza con il sistema: si scrive da tastiera e un clic apre il calendario di sistema (MIGLIORIE-GRAFICHE M4) | Oggi | Nessun limite in v1 |
| Conto | `Picker` (nascosto se esiste un solo conto) | Quello dell'ultima operazione, se non archiviato; altrimenti il primo | Obbligatorio |
| Nota | `TextField` multilinea | Vuota | Facoltativa, massimo 200 caratteri |

**Comportamento:**
- Tastiera su iOS/iPadOS: si chiude trascinando il modulo verso il basso, fino al bordo della tastiera.
- Se cambia il tipo, la categoria viene azzerata quando non è compatibile.
- Uscita con modifiche non salvate (Annulla o swipe giù): `confirmationDialog` "Scartare le modifiche?". Si usa `interactiveDismissDisabled` quando il modulo è stato modificato.
- Dopo il salvataggio: chiusura dello sheet + feedback aptico di successo. Home e Storico si aggiornano da soli tramite observation.
- Su Mac: ⏎ salva, ⎋ annulla.

**Inserimento rapido** (iPhone e iPad, nuova operazione; MIGLIORIE-GRAFICHE G3): sostituisce il modulo per le nuove operazioni. Il modulo completo resta per la modifica e su Mac.
- In alto: **Annulla**, il tipo **Uscita | Entrata** al posto del titolo, **Salva**.
- Importo grande al centro, scritto con un tastierino nel foglio (cifre, separatore dei decimali, cancella; al massimo 2 decimali e 9 cifre intere). Con una tastiera fisica il tastierino sparisce e l'importo si scrive con i tasti.
- **Categorie a pulsante:** le 5 del tipo più usate negli ultimi 90 giorni, poi le altre nell'ordine dell'elenco; **Tutte…** apre l'elenco completo nello stesso foglio. Una categoria scelta da lì va in testa.
- **Già compilati:** categoria (l'ultima usata del tipo, anche cambiando tipo), conto (quello dell'ultima operazione, se non archiviato), data (oggi), nota vuota. Il conto si sceglie da un menu, solo con più di un conto.
- Il conto proposto è l'ultimo usato anche nel modulo completo su Mac.

### 8.6 Impostazioni

| Sezione | Voci |
|---|---|
| Sicurezza | Sblocco con Face ID/Touch ID (switch), Cambia PIN, Blocco automatico (solo Mac: 1/5/15/30 min) |
| Dati | Gestisci categorie, Gestisci conti, Esporta database, Importa database, Annulla ultimo import, Esporta CSV (§ 10), Includi nei backup di sistema (§ 5.5) |
| Generale | Valuta (sempre in sola lettura in v1) |
| Informazioni | Versione, licenze delle componenti di terze parti (SQLCipher, GRDB), privacy ("I tuoi dati non lasciano mai questo dispositivo") |

Questa tabella vale per iPhone e iPad. **Su Mac** (MIGLIORIE-GRAFICHE M3) le Impostazioni sono la scena `Settings` (⌘, e "Impostazioni…" nel menu dell'app), con un riquadro per scheda nella toolbar e il titolo della finestra uguale al riquadro, senza navigazione all'interno. L'ultimo riquadro aperto viene ricordato.

| Riquadro (Mac) | Voci |
|---|---|
| Generale | Valuta (sola lettura), nota sulla privacy |
| Sicurezza | Sezione "Sblocco": Sblocca con Touch ID (interruttore), "Blocca dopo un periodo di inattività" (menu: 1, 5, 15, 30 minuti), PIN con "Cambia PIN…" che apre un foglio. Nota: l'app si blocca anche quando il Mac va in stop o lo schermo si blocca |
| Dati | "Includi nei backup di Time Machine" (§ 5.5); Esporta… e Importa… database, Annulla import…, Esporta CSV… (§ 10), che restano anche nel menu Archivio |
| Conti | Elenco dei conti con selezione, + e − sotto; doppio clic, o "Modifica…" nel menu contestuale, apre l'editor in un foglio. Gli archiviati in fondo, con "Ripristina" |
| Categorie | Lo stesso per le categorie, divise per Uscite ed Entrate; il + chiede se è di uscita o di entrata |

Versione e licenze stanno nella finestra standard **"Informazioni su Home Finances"** del menu dell'app: la versione la mostra il sistema, le licenze di terze parti sono nei Crediti (`ThirdPartyCredits`).

- **Rimuovere** un conto o una categoria su Mac: con − o ⌫ sulla riga selezionata, o dal menu contestuale. Valgono gli stessi avvisi di iPhone e iPad.

- **Cambia PIN:** chiede il PIN attuale e quello nuovo (con conferma). Poi salva nel Keychain un nuovo salt e il nuovo hash, e azzera il contatore dei tentativi.
- **Gestisci categorie:** elenco diviso per Entrate/Uscite. Si possono aggiungere, rinominare, scegliere icona e colore, riordinare e archiviare.
- **Editor di categorie e conti:** titoli "Nuova categoria" / "Modifica categoria" e "Nuovo conto" / "Modifica conto"; come gli editor dei movimenti, con modifiche non salvate chiedono "Scartare le modifiche?" e non si chiudono trascinando.
- **Editor del conto:** nome con l'icona, **Tipo** (menu), **Colore**, saldo iniziale. Cambiando tipo il colore segue quello del tipo, se non è stato scelto a mano. In Gestisci conti ogni riga ha l'icona e il tipo sotto il nome.
- **Gestisci conti:** stesse funzioni. Rimuovere un conto con saldo diverso da zero, che venga cancellato o archiviato, mostra prima un avviso: "Su questo conto restano [saldo]. Prima di rimuoverlo puoi trasferirli su un altro conto.", con i pulsanti "Trasferisci" (solo se c'è un altro conto attivo) e "Rimuovi comunque". L'editor si apre sopra la schermata dei conti, perché su Mac le Impostazioni sono una finestra a parte.

### 8.7 Conti

**Titolo:** "Conti", grande ma fisso nella barra su iOS (§ 9).

- **Card del patrimonio totale** (MIGLIORIE-GRAFICHE C2): il patrimonio grande, con il segno esplicito, e accanto la variazione degli ultimi 6 mesi ("+1.840,00 € in 6 mesi": patrimonio di oggi meno quello alla fine del mese prima dei 6); sotto un grafico ad area del patrimonio a fine mese, senza assi, e due riquadri con liquidità e investimenti. Toccando il grafico si vedono mese, patrimonio, liquidità e investimenti. Senza asset il titolo è "Saldo totale" e i riquadri non ci sono.
- **Patrimonio a fine mese:** la liquidità a fine mese più il valore degli asset di allora: le quote possedute quel giorno (acquisti, vendite, carichi e trasferimenti di quote fino a quel giorno) per l'ultimo prezzo noto fino a quel giorno, dallo storico dei prezzi. Gli **asset già posseduti** (carichi) contano da sempre, come il saldo iniziale di un conto: registrarli non è un guadagno e il patrimonio non salta il giorno del carico. Nei mesi prima del carico valgono il prezzo del giorno del carico, o il primo registrato dopo, e il tooltip lo dice ("1 asset valutato al prezzo del giorno del carico"); il prezzo medio inserito nel carico serve solo al profitto dell'asset. Un asset senza nessun prezzo vale il costo di carico ("1 asset valutato al costo di carico"). Il mese in corso arriva fino alla sua fine, quindi coincide con il numero in testa salvo movimenti registrati per i mesi dopo.
- **Elenco dei conti attivi**, nell'ordine scelto in Gestisci conti (MIGLIORIE-GRAFICHE C3): icona del tipo nel colore del conto, nome e sotto il tipo; a destra il saldo. Con asset, a destra il valore complessivo e sotto il nome anche la liquidità ("Broker · liquidità 1.230,00 €"). Tap → dettaglio del conto. Le stesse icone sono nei menu dei conti degli editor e dei trasferimenti, nella sidebar del Mac e nell'inspector del conto ("Tipo").
- **Investimenti** (MIGLIORIE-GRAFICHE C4), solo con almeno un asset: **Valore** degli asset, **Profitto** non realizzato in euro e in percentuale sul costo di carico ("+962,00 € · +9,4%", sempre con il segno), e la riga **Strumenti** con il numero degli strumenti non archiviati, che apre l'anagrafica (§ 8.9). Il profitto viene dall'anagrafica: valore attuale meno costo di carico degli strumenti posseduti; uno strumento senza prezzo vale il suo costo.
- **Strumenti finanziari:** senza asset resta una riga da sola che apre l'anagrafica, per creare strumenti prima del primo acquisto.
- **Conti archiviati** con saldo diverso da zero, in fondo, in una sezione a parte comprimibile.
- **Toolbar:** **Gestisci conti** (la stessa schermata delle Impostazioni) · menu **"+"** (§ 7.2). Con meno di due conti attivi, "Nuovo trasferimento" propone di aggiungerne uno.
- Con un solo conto attivo, "Nuovo trasferimento" apre l'avviso "Serve un altro conto", con il pulsante "Aggiungi un conto". Lo stesso titolo hanno gli editor dei trasferimenti senza un altro conto.

**Dettaglio conto:**
- lo stesso riquadro dell'elenco (C2), per il conto: il saldo (o, con asset, il patrimonio) con la variazione e la linea degli ultimi 6 mesi; sotto entrate e uscite del mese in corso (senza trasferimenti) e, con asset, liquidità e investimenti;
- **sezione Asset** (§ 8.9), con "Mostra chiusi" per gli asset a quantità zero;
- **Movimenti** (MIGLIORIE-GRAFICHE C1): filtri a pillola **Tutti · Entrate · Uscite · Trasferimenti**, poi gli **ultimi 10** movimenti del filtro scelto, raggruppati per mese ("Dicembre 2026") → dettaglio. I trasferimenti hanno titolo e segno visti dal conto: "Verso Risparmi −200,00 €", "Da Conto principale +200,00 €";
- **"Mostra tutti"**, se i movimenti sono più di 10 → **Movimenti** del conto nello stesso stack di Conti, con lo stesso filtro: tutti i movimenti, a pagine, raggruppati per mese. "Indietro" riporta al conto. Non si passa più dallo Storico;
- toolbar, solo per un conto attivo, perché gli editor propongono solo conti attivi:
  - su iPhone (con "Nuovo movimento" nell'accessorio della tab bar, § 7.2): **Trasferisci**, che parte dal conto, e un menu **"…"** con **Compra asset** · **Aggiungi asset posseduto**;
  - su iPad e Mac: menu **"+"** (§ 7.2) con **Nuova operazione**, **Nuovo trasferimento** (dal conto) e **Compra asset** · **Aggiungi asset posseduto**.

**Sul Mac** (MIGLIORIE-GRAFICHE M5) il conto scelto nella sidebar è un estratto conto (`MacAccountView`):
- in testa il saldo (con gli asset, il valore totale e accanto la liquidità), le entrate e le uscite del mese in corso; sotto il grafico del conto a fine mese degli ultimi 12 mesi, con il valore degli asset (C2): "Saldo negli ultimi 12 mesi", o "Valore negli ultimi 12 mesi" per i conti con asset. Il tooltip di un mese ha liquidità e investimenti;
- la tabella dei movimenti del conto con Data, Descrizione, Categoria, Importo e **Saldo**, il saldo dopo ogni movimento come in un estratto conto; i trasferimenti hanno titolo e segno visti dal conto. Ricerca "Cerca nel conto" in tutti i periodi; doppio clic modifica, ⌫ elimina;
- per i conti con asset, "Movimenti | Asset" nella toolbar, ricordato per conto: Asset è una tabella con Nome, Quote, Prezzo medio, Valore, Profitto (€ e %) e "Mostra chiusi". Un clic mostra l'asset nell'inspector; doppio clic o Invio apre la sua pagina al posto della tabella;
- le pagine aperte da qui si sfogliano con le frecce di cronologia ‹ › nella toolbar, con ⌘[ e ⌘], come nel Finder;
- inspector, con in cima "Movimento", "Asset" o "Conto": il movimento o l'asset scelto, altrimenti valuta, saldo iniziale, numero di movimenti, **Modifica conto…** e **Rimuovi conto…**. Esc o un clic nello spazio vuoto della tabella tolgono la selezione;
- toolbar: Trasferisci… dal conto, "+" con il conto già scelto e gli acquisti di asset.

Le azioni del conto (**Modifica conto…**, **Trasferisci…**, **Rimuovi conto…**) sono anche nel menu contestuale del conto nella sidebar e nel menu **Conto** della barra dei menu. Modifica e rimozione usano lo stesso editor e lo stesso avviso di Gestisci conti (`AccountRemoval`), con lo stesso nome; la rimozione archivia il conto se ha movimenti o asset. Il saldo dopo ogni movimento e i saldi a fine mese vengono da `MovementRepository.observeBalanceHistory(account:)` (una somma progressiva in SQL), che C2 completerà con il valore degli asset.

### 8.8 Trasferimento

**Riga negli elenchi:** simbolo `arrow.left.arrow.right` sul colore `transfer` del DesignSystem, titolo "Conto A → Conto B", nota, data relativa, importo (§ 8.3 per il segno). VoiceOver: "Trasferimento, 200 euro, da Conto principale a Risparmi, oggi".

**Dettaglio:** titolo "Trasferimento"; importo, conti "Da" e "A", data estesa, nota, date di creazione e di ultima modifica. Toolbar: **Modifica** · **Elimina** (con conferma).

**Editor** (sheet, come § 8.5). Titolo "Nuovo trasferimento" / "Modifica trasferimento".

| Campo | Controllo | Default | Validazione |
|---|---|---|---|
| Importo | Campo grande, come nell'editor di operazione | Vuoto | > 0, al massimo 2 decimali |
| Da | `Picker` dei conti attivi, con il saldo | Il conto da cui si è partiti, altrimenti il primo | Obbligatorio |
| A | `Picker` dei conti attivi, escluso quello di origine | Il primo conto diverso dall'origine | Obbligatorio, diverso da "Da" |
| Data | `DatePicker` (solo data) | Oggi | Nessun limite |
| Nota | `TextField` multilinea | Vuota | Facoltativa, massimo 200 caratteri |

- Tasto **Inverti** (`arrow.up.arrow.down`) tra "Da" e "A".
- Importo oltre il saldo del conto di origine: avviso, ma il salvataggio resta possibile.
- In modifica, un conto archiviato già usato dal trasferimento resta selezionato e visibile.
- Annulla, modifiche non salvate, ⏎ ed ⎋ e feedback aptico come nell'editor di operazione.

### 8.9 Asset

Calcoli nel § 6.4, motivazioni in [PIANO-ASSET.md](PIANO-ASSET.md) e [PIANO-ANAGRAFICA-ASSET.md](PIANO-ANAGRAFICA-ASSET.md). Tipi: Azioni, ETF, Obbligazioni, Criptovalute, Materie prime, Altro, ognuno con il suo simbolo.

**Strumenti** (Conti › Strumenti): l'anagrafica.
- In cima **Nuovo strumento**: nome, simbolo e tipo, tutti obbligatori. Un altro strumento con lo stesso nome e simbolo è rifiutato.
- Una riga per strumento: icona del tipo, simbolo, nome e prezzo attuale con la data (o "Prezzo da inserire"), valore e quote su tutti i conti. Gli archiviati sotto "Mostra archiviati".
- **Dettaglio strumento:** valore e profitto/perdita complessivi; prezzo attuale con **Aggiorna prezzo** (vale per tutti i conti), quote e costo di carico su tutti i conti, simbolo e tipo; **Nei conti**, una riga per posizione con quote, prezzo medio, valore e profitto → dettaglio asset; **Prezzi**, lo storico dal più recente, con l'origine, e i prezzi manuali che si tolgono scorrendo; menu **Altro** con Modifica, Archivia o Ripristina, ed Elimina se nessun conto lo ha mai usato.

**Riga nel dettaglio del conto:** simbolo del tipo, nome e simbolo (`VWCE`), quantità, valore, profitto/perdita in valore e percentuale, verde o rosso con il segno. VoiceOver: "ETF, VWCE, 12 quote, 1.320 euro, in profitto del 6,4 %".

**Dettaglio asset:**
- in alto, come gli altri dettagli: valore grande, poi icona e nome, poi profitto/perdita non realizzati in valore e percentuale;
- sotto, i pulsanti **Compra** · **Vendi** · **Trasferisci** (verso un altro conto), solo quelli possibili;
- profitto/perdita realizzati;
- quantità, prezzo medio di carico, prezzo attuale con la data dell'ultimo aggiornamento, o "prezzo da inserire";
- **Aggiorna prezzo**: prezzo per unità (fino a 8 decimali) e data, default oggi;
- movimenti dell'asset, compresi i carichi di asset già posseduti → dettaglio del movimento con Modifica ed Elimina;
- **Aggiorna prezzo** e **Modifica strumento** (nel menu) agiscono sullo strumento, per tutti i conti; **Lo strumento in tutti i conti** apre il suo dettaglio;
- toolbar: menu con **Modifica strumento** e **Archivia** o **Elimina**.
- **Trasferisci:** quantità (default tutta), conto di destinazione, data e nota. Le quote vanno nella posizione dello stesso strumento, creata se il conto non ce l'ha. Sotto, il prezzo medio che arriva. In modifica restano fissi. Dettagli in [PIANO-ASSET.md § 5](PIANO-ASSET.md#5-estensione-trasferimento-di-asset-tra-conti).

**Riga di acquisto e vendita negli elenchi:** simbolo `arrow.down.to.line` per l'acquisto e `arrow.up.to.line` per la vendita (`tray.and.arrow.down` per un asset già posseduto, nel dettaglio dell'asset), sul colore `investment` del DesignSystem, titolo "Acquisto VWCE" / "Vendita BTC", sotto quantità e conto, importo con "−" per l'acquisto e "+" per la vendita.

**Editor Compra / Vendi** (sheet, come § 8.5):

| Campo | Controllo | Default | Validazione |
|---|---|---|---|
| Strumento | `Picker`: "In questo conto", poi "Altri strumenti" dell'anagrafica (acquisto e carico), poi "Nuovo strumento" | L'asset da cui si è partiti | Obbligatorio |
| Quantità | Campo numerico, fino a 8 decimali | Vuoto | > 0; in vendita non oltre il posseduto alla data |
| Prezzo unitario | Campo numerico, fino a 8 decimali | Il prezzo attuale, se c'è | > 0 |
| Totale | Quantità × prezzo, arrotondato al centesimo; correggibile con l'importo esatto del broker | — | > 0; in acquisto non oltre la liquidità del conto |
| Data | `DatePicker` (solo data) | Oggi | Nessun limite |
| Nota | `TextField` multilinea | Vuota | Facoltativa, massimo 200 caratteri |

- Sotto il totale: liquidità disponibile (acquisto) o quantità posseduta (vendita). Oltre il limite non si salva.
- Nessun campo per le commissioni: si includono nel totale.
- Il prezzo parte da quello attuale dello strumento; dopo il salvataggio il prezzo del movimento entra nello storico (§ 6.4).
- **Nuovo strumento:** nome, simbolo e tipo, obbligatori. Con nome e simbolo già nell'anagrafica si usa quello esistente, e un avviso lo dice.

**Aggiungi asset posseduto:** nuovo asset o asset del conto, quantità, prezzo medio di carico oppure costo totale, data (default oggi). "Non cambia la liquidità del conto."

**Archiviazione:** un asset senza movimenti si elimina; con movimenti si archivia e non si può più comprare. Con quantità diversa da zero, archiviarlo chiede conferma: il suo valore resta nel patrimonio.

### 8.10 Statistiche

Quanto è entrato o uscito in un periodo, categoria per categoria.

È il quarto segmento dello Storico (§ 8.3), e si apre anche dalle viste di un mese o di un anno e da "Tutte" in Home (MIGLIORIE-GRAFICHE S1, S2, S3).

- In testa, su una riga (una sotto l'altra se non ci stanno): il periodo come pulsante con menu ("Dicembre 2026 ▾": **Mese | Anno**, periodo corrente, precedente e successivo, ultimi 12 mesi o 5 anni) e **Uscite | Entrate** (default: Uscite). Niente periodi futuri. Passando da anno a mese si ritrova il mese di prima, nell'anno scelto.
- **Riepilogo:** "Uscite di dicembre" con il totale, e la variazione sulla media degli ultimi 3 mesi, o sull'anno precedente nella vista Anno ([CONFRONTO-MEDIA.md](CONFRONTO-MEDIA.md)). Toccando la variazione si apre la spiegazione; su Mac è anche il tooltip.
- **Includi investimenti** (S4): spento di default e ricordato tra un'apertura e l'altra; compare solo se il periodo ha acquisti (tra le uscite) o vendite (tra le entrate), con il loro importo. Vale anche per il confronto e per il report CSV.
- **Categorie in barre ordinate**, dalla più alta, con la barra relativa alla categoria più alta: icona, nome, importo, numero di movimenti, quota sul totale e variazione sulla propria media ("↑ 12%", "↓ 20%", "= media", "nuova"). Le categorie archiviate compaiono come le altre. Toccando una categoria si aprono i suoi movimenti nel periodo (§ 8.3).
- Acquisti e vendite di asset, se inclusi, non hanno categoria: compaiono come "Acquisti di asset" tra le uscite e "Vendite di asset" tra le entrate, nel colore degli investimenti. Si aprono come le categorie, sui soli acquisti o sole vendite del periodo ("Acquisti di asset · Dicembre 2026"), senza i filtri Tipo e Categoria. Con l'interruttore acceso la somma delle righe è il totale del periodo, uguale a quello dei segmenti Mesi e Anni. I trasferimenti non contano.
- Il saldo del mese, in Home e nei segmenti Mesi e Anni, conta sempre acquisti e vendite (§ 6.4): la liquidità cambia comunque. Cambia solo come le Statistiche dividono le spese.
- Lettura reattiva come le altre (§ 6.3): una modifica si vede subito.
- Toolbar: **Esporta CSV** crea il report del periodo mostrato (§ 10.5); disattivato se il periodo non ha entrate né uscite.

**Mac** (MIGLIORIE-GRAFICHE M6): voce della sidebar, con gli stessi dati in un'altra forma.

- Toolbar: **Mese | Anno**, ‹ periodo › (il periodo è un menu), **Uscite | Entrate**, **Esporta CSV…**.
- Riepilogo su una riga: totale, variazione sulla media in percentuale e in euro, la media, la casella "Includi investimenti" con l'importo.
- Due riquadri: le categorie in barre con la variazione, e l'andamento di entrate e uscite (i 12 mesi fino a quello mostrato, o i mesi dell'anno). Come il resto delle Statistiche, l'andamento e le tabelle di mesi e anni seguono "Includi investimenti"; i segmenti Mesi e Anni di iPhone e iPad contano invece sempre acquisti e vendite (§ 6.4).
- Tabella delle categorie con Movimenti, Importo, Quota, media e Variazione, ordinabili; la colonna del periodo precedente è facoltativa e nascosta di default. Doppio clic: i movimenti della categoria.
- Vista Anno: tabelle Categorie | Mesi | Anni. Doppio clic su un mese lo apre nei Movimenti; su un anno ne mostra i mesi.

---

## 9. Linee guida UI trasversali

- **HIG:**
  - nelle sezioni principali (Home, Storico, Conti) titolo grande ma fisso nella barra (`.inlineLarge`), uguale ovunque: un titolo che si comprime, con selettore e ricerca fissati sotto, scattava nel rimbalzo in cima (§ 8.3);
  - SF Symbols per tutte le icone;
  - su Mac gli elenchi con lo stile `.inset`; fanno eccezione le colonne di Storico e Conti e la Home, in stile sidebar, perché con `.inset` il Mac a volte non misura le righe e taglia quelle più alte (nella Home al primo avvio, quando le sezioni arrivano dopo il primo disegno);
  - componenti comuni del DesignSystem invece di layout copiati: `CircleIcon` per le icone su cerchio colorato, `MovementRowLayout` per le righe dei movimenti, `DetailHeader` per le testate dei dettagli, `ActionButtonRow` per i pulsanti d'azione, `HeroSymbol` per il simbolo grande delle schermate a tutto schermo (64 pt, con il Dynamic Type); misure ripetute in `DesignMetrics` e `sheetFrame()`;
  - Liquid Glass solo per barre e controlli sopra il contenuto (tab bar, toolbar, accessorio "Nuovo movimento"): `.glassProminent` per l'azione principale delle schermate a tutto schermo; dentro elenchi e schede gli stili standard, come `.bordered` per i pulsanti d'azione (MIGLIORIE-GRAFICHE G1, § 5);
  - `CircleIcon` su fondo tinto: cerchio molto chiaro e simbolo scuro della stessa tinta, al contrario in modalità scura, leggibile con ogni colore di categoria (G5);
  - colori di stato: rosso per un errore che impedisce di salvare, arancione per un avviso che lo lascia fare (per esempio un trasferimento oltre il saldo). Il colore `transfer` non si usa mai per testi toccabili, perché è vicino al blu dell'accento;
  - colori semantici di sistema più quattro token del DesignSystem: `income` (verde), `expense` (rosso), `transfer` (blu/indaco) e `investment` (per acquisti e vendite di asset), con varianti chiare e scure e le due per "Aumenta contrasto" (G5).
- **Accessibilità:**
  - Dynamic Type supportato fino alle dimensioni di accessibilità;
  - etichette VoiceOver sugli importi (es. "Uscita, 45 euro e 20, Spesa, oggi");
  - contrasto conforme;
  - il colore non è mai l'unico indicatore: il segno +/− è sempre presente.
- **Dark mode** supportata nativamente.
- **Feedback aptico** (`sensoryFeedback`): successo al salvataggio, errore sul PIN sbagliato.
- **Localizzazione:** italiano come lingua base. Importi e date sempre formattati con la `Locale`. Tutti i testi passano da chiavi localizzabili e, a runtime, vengono cercati nel catalogo dell'app. Xcode però non estrae da solo le stringhe dei pacchetti: per aggiungere l'inglese vanno inserite nel catalogo, a mano o con un catalogo per modulo.
- **Privacy nello switcher:** overlay sfocato quando `scenePhase == .inactive` (§ 5.5).

---

## 10. Export e import del database (sincronizzazione manuale)

### 10.1 Principio

- Non c'è sincronizzazione automatica. Per allineare i dispositivi, l'utente **esporta il database** da un dispositivo e lo **importa** sull'altro, per esempio via AirDrop, app File, iCloud Drive o email.
- L'import **sostituisce interamente** il database locale. Non c'è unione dei dati in v1.
- Flusso tipico:
  - si lavora su un dispositivo alla volta;
  - prima di passare all'altro si esporta il database da quello usato per ultimo;
  - lo si importa sull'altro.

### 10.2 Formato del file

- **Estensione:** `.homefinances`. Senza password è un file SQLite standard, apribile con qualsiasi strumento SQLite.
- **Con password:** `magic HFENCDB1 (8 byte) | iterazioni (4) | salt (16) | nonce + dati cifrati + tag`.
  - AES-256-GCM (CryptoKit), con l'intestazione autenticata: un file manomesso non si apre;
  - chiave derivata con PBKDF2-HMAC-SHA256, 1.000.000 di iterazioni, salt casuale;
  - le iterazioni le dichiara il file, che non è attendibile: oltre 10.000.000 viene rifiutato;
  - la password viene normalizzata in forma Unicode canonica, così funziona uguale su dispositivi diversi.
- **Tipo di file (UTType):**
  - dichiarato come **Exported Type** in Info.plist, per esempio `it.<nomesviluppatore>.homefinances.database`;
  - conforme a `public.database` e `public.data`.
- **Associazione all'app:** registrata come **Document Type**, con l'app come handler principale. Toccare un file `.homefinances` in File, AirDrop o Mail apre l'app e avvia l'import.
- **Nome predefinito:** `Home Finances <dispositivo> <AAAA-MM-GG HHmm>.homefinances`, per esempio `Home Finances iPhone 2026-10-30 2145.homefinances`.
- **Contenuto:** l'intero database (conti, categorie, operazioni, trasferimenti, `app_metadata`, tabella delle migrazioni GRDB).
- **Esclusi dal file:** PIN, impostazioni di biometria e preferenze locali come il timeout di blocco.

### 10.3 Export

Con la cifratura (§ 5.7) la copia esce in chiaro anche dal database cifrato: si apre su un altro dispositivo, con un'altra chiave, e a proteggerla è la password facoltativa.

- **Punti di accesso:**
  - Impostazioni › Dati › **Esporta database**;
  - su Mac anche **File › Esporta database…** (⇧⌘E).
- **Procedura:**
  1. copia consistente del DB in un file temporaneo con `sqlcipher_export`, sulla connessione di scrittura, sicura anche con l'app in uso. Il file è compatto e senza WAL separato. L'API di backup di SQLite, usata prima della cifratura, non copia tra un file cifrato e uno in chiaro;
  2. consegna all'utente:
     - **iOS/iPadOS:** foglio di condivisione di sistema, che include AirDrop, Salva su File, Mail e Messaggi. Non `ShareLink`, che non segnala quando ha finito;
     - **macOS:** `fileMover`, cioè il pannello Salva, che sposta il file temporaneo dove sceglie l'utente.
- **Opzioni** prima dell'export: "Proteggi con password", attiva di default. Password di almeno 8 caratteri, con conferma. Non è recuperabile: se viene dimenticata, il file non si apre più.
- **Avviso** se si disattiva la protezione: "Il file contiene tutti i tuoi dati finanziari e non è protetto da password. Conservalo e invialo solo in modo sicuro."
- Dopo l'export, il file temporaneo viene cancellato.

### 10.4 Import

Con la cifratura (§ 5.7) il file controllato viene cifrato con la chiave del dispositivo prima della sostituzione, e le copie di sicurezza sono cifrate.

- **Punti di accesso:**
  - Impostazioni › Dati › **Importa database** (`fileImporter`, filtrato sul tipo `.homefinances`);
  - su Mac anche **File › Importa database…** (⇧⌘I);
  - apertura di un file `.homefinances` dall'esterno (`onOpenURL` / `handlesExternalEvents`).
- Se l'app è bloccata, l'import parte **solo dopo lo sblocco**.

**Procedura:**

1. Copia del file scelto in una cartella temporanea dell'app (con `startAccessingSecurityScopedResource` se serve). Se il file è protetto si chiede la password e lo si decifra; con una password errata si può riprovare.
2. **Validazione** del file copiato, aperto in sola lettura:
   - è un database SQLite valido, `PRAGMA integrity_check` restituisce `ok` e `foreign_key_check` non trova errori;
   - contiene le tabelle attese e `app_metadata`; un file esportato prima del consolidamento dello schema (§ 6.2) è rifiutato;
   - ogni trasferimento ha conti di origine e destinazione diversi;
   - ogni movimento di asset ha tipo, quantità e importo validi; ogni trasferimento di asset collega asset esistenti di conti diversi con la stessa valuta; strumenti e prezzi sono leggibili e i prezzi non negativi; ripercorrendo tutti gli asset insieme, nessuna vendita o trasferimento supera le quote possedute in quel momento;
   - il file non è attendibile: si rifiuta se contiene trigger o viste, che eseguirebbero codice del file, se le migrazioni applicate non sono una sequenza iniziale di quelle dell'app, se lo schema è diverso da quello che l'app crea con le stesse migrazioni, o se una riga non è leggibile;
   - versione dello schema:
     - **uguale o precedente** → accettato; le migrazioni si eseguono dopo l'import;
     - **più recente** di quella dell'app → rifiutato con il messaggio "Questo file è stato creato da una versione più recente dell'app. Aggiorna l'app e riprova."
3. **Schermata di confronto**, che va confermata:

| | Dati attuali (questo dispositivo) | File da importare |
|---|---|---|
| Ultima modifica | data/ora + dispositivo | data/ora + dispositivo |
| Movimenti (operazioni, trasferimenti, acquisti, vendite e trasferimenti di asset) | numero | numero |
| Movimento più recente | data | data |

   - Se i dati attuali sono **più recenti** del file, compare un avviso in evidenza: "I dati su questo dispositivo sono più recenti del file. Importando perderai le modifiche successive al [data]."
   - Se il `database_id` è diverso (i dati vengono da un database creato altrove), l'avviso lo dice esplicitamente.
   - Pulsanti: **Sostituisci i dati** (distruttivo, rosso) / **Annulla**.
4. **Copia di sicurezza automatica** del DB attuale in `Application Support/<bundle-id>/Backups/prima-import-<timestamp>.homefinances`. Si conservano le **ultime 3**.
5. **Sostituzione:**
   - chiusura del `DatabasePool`;
   - sostituzione atomica del file (`FileManager.replaceItemAt`), con eliminazione dei vecchi file `-wal` e `-shm`;
   - riapertura del DB ed esecuzione delle migrazioni.
6. **Aggiornamento dell'interfaccia:**
   - azzeramento della navigazione;
   - ritorno alla Home;
   - messaggio di conferma: "Dati importati: N movimenti".
7. **In caso di errore** in qualsiasi passo dopo la copia di sicurezza, si ripristina automaticamente la copia e si mostra l'errore.

- **Annulla ultimo import:** in Impostazioni › Dati si ripristina l'ultima copia di sicurezza. È disponibile se esiste almeno una copia.

### 10.5 Export CSV (solo lettura)

- Impostazioni › Dati › **Esporta CSV**, per l'uso in Excel o Numbers.
- Campi: `data;tipo;importo;valuta;categoria;conto;nota`, separatore `;`, UTF-8 con BOM, importi con la virgola decimale.
- Un trasferimento è una riga sola: `tipo` = "Trasferimento", `categoria` vuota, `conto` = "Conto A → Conto B".
- Acquisti e vendite di asset: una riga per movimento, `tipo` = "Acquisto" / "Vendita", `categoria` vuota, nella nota l'asset e la quantità. I carichi di asset già posseduti non sono movimenti di liquidità e non ci sono.
- Trasferimenti di asset: una riga, `tipo` = "Trasferimento asset", importo vuoto, `conto` = "Conto A → Conto B", nella nota l'asset e la quantità.
- Non è reimportabile: per spostare i dati tra dispositivi si usa il file `.homefinances`.
- **Report di un periodo**, da Statistiche › **Esporta CSV** (§ 8.10): `Home Finances 2026-12.csv` per un mese, `Home Finances 2026.csv` per un anno. Stesso formato (separatore `;`, UTF-8 con BOM, virgola decimale), in un solo file:
  - in testa: titolo del periodo, primo e ultimo giorno, valuta;
  - **Uscite per categoria** e **Entrate per categoria**, con colonne `categoria;movimenti;importo;quota %`, dalla più alta, e una riga di totale. Acquisti e vendite di asset come "Acquisti di asset" e "Vendite di asset", come nelle Statistiche. Con "Includi investimenti" spento (S4) non entrano nelle categorie né nel totale, e compaiono sotto il totale come "Acquisti di asset (esclusi)" e "Vendite di asset (esclusi)";
  - **Saldo** del periodo, sempre con acquisti e vendite: con gli investimenti esclusi non è la differenza tra i due totali;
  - **Movimenti**: le righe del periodo con le colonne dell'export completo.
- Un testo che inizia con `=`, `+`, `-` o `@` viene preceduto da `'`, perché Excel lo eseguirebbe come formula.

### 10.6 Fuori scope v1

- Unione (merge) di due database. Gli UUID e `updated_at` su ogni riga la rendono possibile in futuro.
- Import da CSV o estratti conto bancari.
- Protezione con password del CSV e delle copie di sicurezza interne.

---

## 11. Test

**Unit test (Swift Testing):**
- `Core`: conversione Decimal ↔ unità minori, arrotondamenti, formattazione, calcolo del mese, regole di validazione dell'editor.
- `Persistence` (DB in memoria):
  - migrazioni;
  - CRUD;
  - vincoli (importo > 0, coerenza tipo/categoria, `RESTRICT` sulle FK);
  - aggregati mensili e annuali, compresi i casi limite: fine mese, anni bisestili, mesi senza operazioni;
  - trasferimenti: vincoli (conti diversi, stessa valuta, `RESTRICT`), elenco dei movimenti con ordine, pagine, filtri e ricerca, saldi dei conti, totali del mese invariati;
  - copia di sicurezza prima di una migrazione da applicare;
  - asset: costo medio (acquisti a prezzi diversi, vendita parziale, vendita totale e nuovo acquisto, carico pregresso), realizzato e non realizzato, quantità e prezzi a 8 decimali, liquidità con acquisti e vendite ma senza carichi, aggregati del mese con gli investimenti, acquisto oltre la liquidità e vendita oltre il posseduto rifiutati anche modificando o eliminando un movimento passato;
  - strumenti condivisi tra conti, storico dei prezzi, nomi unici;
  - **prestazioni** (`PerformanceTests`): dieci anni di dati in un database cifrato su file (50.000 operazioni, 5.000 trasferimenti, 50 strumenti con 5.000 movimenti), con i tempi di Storico, saldi, posizioni, anagrafica, totali e scritture. Partono solo con la variabile d'ambiente `HF_PERFORMANCE=1` (in Xcode: Product › Scheme › Edit Scheme › Test › Arguments); stampano i tempi e falliscono oltre 1 s per una lettura e 2 s per una scrittura.
- Feature (modelli `@Observable`): editor di operazione, di trasferimento, di acquisto e vendita e di asset posseduto, Home, Storico con i movimenti e i filtri, tab Conti con gli asset.
- `Security`:
  - verifica del PIN corretto e di uno errato;
  - progressione dei tempi di attesa;
  - cambio PIN;
  - disattivazione della biometria quando cambia `evaluatedPolicyDomainState`;
  - ripristino da backup senza PIN → richiesta di un nuovo PIN.

**Test di integrazione:**
- apertura del DB su file reale in WAL, con letture concorrenti durante una scrittura;
- export → import: i dati importati sono identici (conteggi e checksum per tabella), incluso `app_metadata`;
- import di un file con schema precedente → migrazioni eseguite correttamente, anche di un file `v1` senza trasferimenti;
- export → import con trasferimenti: stessi conti e stessi saldi;
- export → import con asset: stesse posizioni, stessi prezzi e stessa liquidità; import di un file `v2`;
- import rifiutato in questi casi:
  - schema più recente;
  - file non SQLite;
  - file SQLite senza le tabelle attese;
  - `integrity_check` fallito;
  - migrazioni non in sequenza, o schema diverso da quello della stessa versione;
  - trasferimento da un conto a sé stesso;
  - vendita di un asset oltre la quantità posseduta;
- errore simulato durante la sostituzione → ripristino automatico della copia di sicurezza, senza perdita di dati;
- rotazione delle copie di sicurezza (ne restano 3) e "Annulla ultimo import";
- export eseguito mentre è in corso una scrittura → file consistente.

**Prova manuale di sincronizzazione:** export da iPhone → AirDrop → import su Mac, e ritorno dal Mac all'iPad tramite iCloud Drive.

**Prove manuali dell'interfaccia** (nessun UI test automatico, per scelta):
- onboarding;
- inserimento di un'operazione da Home → presenza in Storico;
- navigazione Anni → Mesi → Operazioni;
- blocco al ritorno dal background, anche con aperti l'editor di trasferimento o Gestisci conti;
- trasferimento dal tab Conti → saldi aggiornati nei due conti → presente nello Storico e tra le ultime operazioni della Home;
- filtro per conto nello Storico: segno giusto sui trasferimenti in entrata e in uscita, conto scelto visibile nel menu Filtri (sul Mac nella pillola, che si chiude con la ✕);
- dettaglio di un conto → filtri a pillola → "Mostra tutti" con lo stesso filtro → dettaglio di un movimento → "Indietro" fino al conto; trasferimenti con "Verso …" e "Da …" e il segno giusto;
- "Trasferisci" con un solo conto attivo → avviso e "Aggiungi un conto";
- rimozione di un conto con saldo → avviso, "Trasferisci" e "Rimuovi comunque", anche dalla finestra delle Impostazioni su Mac;
- su Mac e iPad un solo "Trasferisci" con un conto selezionato, e ⇧⌘N / ⌘3 da tastiera;
- VoiceOver e dimensioni di accessibilità sulle righe dei trasferimenti e dei conti;
- asset già posseduto su un conto → liquidità invariata → "Aggiorna prezzo" → profitto/perdita;
- acquisto oltre la liquidità rifiutato; acquisto valido → liquidità ridotta, uscita nel mese, riga nello Storico e filtro "Investimenti";
- vendita parziale → prezzo medio invariato, realizzato corretto, entrata nel mese;
- trasferimento di parte delle quote su un altro conto, con "Nuovo asset", copia di quello di origine, → stesso prezzo medio nei due conti, liquidità e totali del mese invariati → presente nello Storico per entrambi i conti, senza importo;
- eliminazione di un trasferimento le cui quote sono già state vendute → rifiutata con la spiegazione;
- Conti › Strumenti › Aggiorna prezzo → stesso prezzo in tutti i conti che hanno lo strumento; un prezzo manuale tolto → torna quello dell'ultimo acquisto del giorno;
- Compra in un conto senza lo strumento → "Altri strumenti" con il prezzo attuale → nasce la posizione;
- nuovo strumento con nome e simbolo già presenti → rifiutato nell'anagrafica, riusato in Compra con l'avviso;
- installazione da zero su iPhone, iPad e Mac dopo il consolidamento del database: onboarding, conti, operazioni, strumenti e asset;
- due conti o due categorie dello stesso tipo con lo stesso nome → rifiutati con il messaggio;
- import di un file esportato prima del consolidamento → rifiutato, dati invariati;
- VoiceOver e dimensioni di accessibilità sulle righe degli asset e nel loro dettaglio.

**Prove manuali per piattaforma:** iPhone (compatto), iPad (regolare + Split View/Stage Manager), Mac (finestra ridimensionata al minimo).

---

## 12. Piano di sviluppo

| Sprint | Contenuto | Uscita |
|---|---|---|
| 0 | Progetto multipiattaforma, pacchetti, GRDB via SPM, UTType `.homefinances` in Info.plist | Il DB si apre su iPhone, iPad e Mac |
| 1 | `Security`: PIN, biometria, AppLock, ciclo di vita, onboarding | Si sblocca e si blocca correttamente |
| 2 | `Persistence`: schema v1, dati iniziali, repository, query aggregate + test | Strato dati completo e testato |
| 3 | Navigazione (TabView, router, sheet) + Editor operazione | Si inseriscono e modificano operazioni |
| 4 | Home | Riepilogo mensile funzionante |
| 5 | Storico: Operazioni, Mesi, Anni, grafici, ricerca e filtri | Storico completo |
| 6 | Impostazioni, gestione categorie e conti, export/import | Funzionalità v1 complete |
| 7 | Accessibilità, localizzazione, rifinitura Mac (menu, scorciatoie), UI test | Release candidate |

Dopo la v1: **conti e trasferimenti**, in 8 step, descritti in [PIANO-CONTI-TRASFERIMENTI.md](PIANO-CONTI-TRASFERIMENTI.md).

**Prima del primo rilascio:**
- togliere `eraseDatabaseOnSchemaChange` da `AppDatabase.migrator` (PIANO-CONSOLIDAMENTO-DB, decisione 6): dopo il rilascio un cambio di schema non deve mai cancellare dati;
- da lì in poi, nessuna modifica alla migrazione `v1`: ogni cambiamento con una migrazione nuova (§ 6.2).

---

## 13. Fuori scope v1 (possibili evoluzioni)

- Rotazione della chiave del database (ricifrare tutto con una chiave nuova), dopo la cifratura del § 5.7.
- Sincronizzazione **automatica** tra dispositivi e unione (merge) di database diversi. In v1 la sincronizzazione è manuale (§ 10). Gli UUID e `updated_at` sono già predisposti.
- Multi-valuta con conversione, compresi i trasferimenti tra conti con valute diverse.
- Trasferimenti ricorrenti.
- Budget per categoria.
- Operazioni ricorrenti.
- Widget, App Intents / Siri, Apple Watch.
- Import da CSV o estratti conto bancari.
- Allegati (foto degli scontrini).
- Asset: prezzi scaricati dalla rete, facoltativi, che però violerebbero il principio "nessun dato in rete" (§ 2); commissioni come campo a sé; dividendi e cedole collegati all'asset (oggi si registrano come entrate); asset in un'altra valuta; frazionamenti; metodi FIFO o per lotti; storico dei prezzi e grafici del portafoglio.

---

## 14. Decisioni aperte

| # | Decisione | Proposta |
|---|---|---|
| 1 | ~~Posizione del pulsante "Nuova operazione"~~ | **Decisa:** Opzione A (solo toolbar, senza accessorio sopra la tab bar), conforme alle HIG |
| 2 | Valuta | Una sola valuta per tutta l'app in v1 |
| 3 | ~~Cancellazione dei dati dopo N PIN errati~~ | **Decisa:** no in v1 |
| 4 | Multi-finestra su Mac | No in v1 |
| 5 | ~~Ultime 3 operazioni in Home: assolute o del mese selezionato~~ | **Decisa:** assolute |
| 6 | ~~Libreria di accesso dati~~ | **Decisa:** SQLite + GRDB diretto |
| 7 | ~~Database incluso nel backup di sistema~~ | **Decisa:** a scelta dell'utente nelle Impostazioni, escluso di default (fino alla 1.24 era incluso) |
| 8 | ~~Trasferimenti tra conti e tab Conti~~ | **Decise** il 7 novembre 2026: le 10 scelte sono in [PIANO-CONTI-TRASFERIMENTI.md § 4](PIANO-CONTI-TRASFERIMENTI.md#4-decisioni) |
| 9 | ~~Cifratura del database~~ | **Decisa** il 14 novembre 2026: SQLCipher, chiave protetta da PIN, Secure Enclave e biometria; le 7 scelte sono in [PIANO-CIFRATURA.md § 5](PIANO-CIFRATURA.md#5-decisioni) |
| 10 | ~~Asset nei conti~~ | **Decisi** il 5 dicembre 2026: prezzo inserito a mano, acquisti e vendite nelle entrate e uscite, costo medio; le 14 scelte sono in [PIANO-ASSET.md § 4](PIANO-ASSET.md#4-decisioni), le 9 sul trasferimento di asset nel § 5.6 |
