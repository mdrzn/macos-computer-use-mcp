# <a href="https://github.com/mdrzn/macos-computer-use-mcp/releases"><img align="right" height="20" src="https://shieldcn.dev/github/downloads-all/mdrzn/macos-computer-use-mcp.svg?split=true&amp;label=downloads" alt="Download delle release"></a> <a href="README.it.md" title="Italiano"><img align="right" width="22" height="22" src="https://github.githubassets.com/images/icons/emoji/unicode/1f1ee-1f1f9.png?v8" alt="IT"></a><a href="README.md" title="English"><img align="right" width="22" height="22" src="https://github.githubassets.com/images/icons/emoji/unicode/1f1ec-1f1e7.png?v8" alt="EN"></a>&nbsp; macOS Computer Use MCP

Un server MCP Swift per Codex, Claude Code e altri client stdio. Cattura una singola finestra Mac, cerca testo, ispeziona i controlli accessibili e mostra le azioni prima di abilitare l'input reale.

**0.3.0 · Sperimentale**  |  [Versione Windows](https://github.com/mdrzn/windows-computer-use-mcp)  |  [Configurazione Remota](remote/README.md)  |  [AGPL-3.0-only](LICENSE)

![Illustrazione di un test che localizza Salva documento a x 163 e y 100](docs/mac-use.svg)

## Avvio rapido

Usa un SDK macOS recente, gli strumenti da riga di comando di Xcode e una copia del repository con permessi di scrittura. Il progetto è sviluppato su Apple Silicon. Il server e il menu usano Swift e i framework di macOS. Python è facoltativo e serve per i modelli, l’accesso remoto e i test di integrazione.

```sh
git clone https://github.com/mdrzn/macos-computer-use-mcp.git
cd macos-computer-use-mcp
./build.sh
bin/mac-use --selftest
open bin/MacUseMenu.app
codex mcp add mac-use -- "$PWD/bin/mac-use"
```

Per Claude Code usa `claude mcp add --transport stdio mac-use -- "$PWD/bin/mac-use"`. Gli altri client possono lanciare il percorso assoluto a `bin/mac-use` tramite stdio. Il launcher italiano **Attiva Codex.command** costruisce, registra e apre anche il menu.

Esegui `bin/mac-use --permissions` per richiedere la registrazione dello schermo per la cattura e l'accessibilità per l'ispezione e l'input. Controlla l'host responsabile in Impostazioni di Sistema → Privacy e Sicurezza. Riavvia quell'host se richiesto. Ricostituire gli esecutivi firmati ad hoc può richiedere una nuova approvazione. Avvia una sessione client fresca e chiedi a `status` di eseguire.

> Apri un documento vuoto in TextEdit. Usa mac-use per trovare la sua finestra, catturarla e mostrare la digitazione di «Hello». Resta in modalità dry-run e segnala se è stato inviato qualche input.

## Modalità di controllo

| Modalità | Comportamento |
| --- | --- |
| `dry-run` | Predefinito per ogni connessione. Convalida le azioni e mostra i passaggi senza inviare input. Cattura, OCR e inferenza continuano a funzionare. |
| `background` | Mira alla finestra principale visibile dell'app. Usa l'accessibilità per i controlli supportati e l'inserimento di testo, ed eventi diretti al processo per altri gesti. Un'app può ignorare gli eventi o attivarsi da sola. Non c'è un passaggio automatico a guida remota. |
| `drive` | Usa il puntatore e la tastiera desktop condivisi. Richiede un target in primo piano. I client locali non limitati possono richiedere il focus. |

Per l'input reale, scegli **Abilita input** nel menu MCP, poi chiama `set_mode` con la modalità desiderata e cattura di nuovo la finestra. Il menu concede a tutti i **client capaci di controllo** una finestra di 15 minuti. La barra dei menu mostra l'attività e un punto solido mentre l'input è attivo. Metti in pausa o disabilita l'input per revocarlo. Dopo averlo riabilitato, seleziona nuovamente una modalità. L'autorizzazione di un menu fermato scade entro quattro secondi.

**Stop** con il menu, **Pausa.command**, o due premute di Esc entro un secondo quando è disponibile la monitoraggio globale delle chiavi. Controlla nel menu la permission Input Monitoring e riapri dopo aver concesso l'accesso. Gli eventi già consegnati possono ancora avere effetto. Verifica il risultato prima di riprovare qualsiasi azione interrotta.

Il server condivide il tuo desktop acceduto. Non crea VM o desktop indipendenti. Usa client affidabili, chiudi finestre sensibili e sorveglia le azioni. Un processo locale con accesso di scrittura al checkout può modificare gli stessi file di controllo. Mantieni il checkout privato. Questi controlli non isolano i client eseguiti come tuo utente.

## Strumenti

- **Osserva** con `status`, `windows`, `screenshot`, `inspect`, `ocr`, `find` e `wait_for`. Vision legge italiano e inglese. Un fallback opzionale Homebrew Tesseract gestisce gli errori di Vision. Status riporta la durata della chiamata precedente in millisecondi.
- **Agisci** con `set_mode`, `focus`, `move`, `click`, `double_click`, `drag`, `scroll`, `type_text`, `press_keys`, `batch` e `act`. Una sequenza può contenere fino a 12 passaggi sulla stessa finestra. Se un passaggio fallisce, quelli precedenti possono avere già avuto effetto.
- **Localizza** con `predict`. Le etichette esatte usano OCR. Per un click via `act`, l'etichetta deve corrispondere in modo unico tra due catture. Le previsioni del modello possono perdere il target. Ispeziona prima la anteprima.
- **Gestisci** inferenza locale opzionale con `warmup` e `close`. Ogni client ha il proprio worker Dexter che esce dopo cinque minuti di inattività.
- **Detta** con `voice_instruction` da un client locale capace di controllo.

Usa l'ID della finestra stringa da `windows`. Le coordinate iniziano dall'angolo superiore sinistro dell'ultima immagine, con un lato massimo di 1568 pixel. Una regione screenshot è [sinistra, alto, larghezza, altezza] in pixel immagine completa. Azioni successive usano coordinate relative al crop. Ricattura dopo modifiche. Un esempio `act` richiesta è `{"window":"123","label":"Salva documento","gesture":"click"}`.

## Modelli locali opzionali

Su Apple Silicon, esegui `./model/install.sh` per [Dexter-1](https://github.com/Steelman-Labs/dexter) o `./voice/install.sh` per [Cohere Transcribe 2 via MLX Audio](https://huggingface.co/mlx-community/cohere-transcribe-2.0-6bit). Gli installer scaricano dipendenze e pesi modello sotto .refs. Rivista i termini upstream prima dell'uso.

Seleziona **Registra istruzione** nel menu. Consenti l'accesso al microfono, parla in italiano per fino a 15 secondi e rileggi il trascritto. Approvarlo rende il testo disponibile una volta al primo cliente locale idoneo per 60 secondi. Chiedi al cliente di chiamare `voice_instruction`. Lo strumento restituisce testo. Il tuo agente decide cosa fare con esso. L'audio temporaneo viene rimosso dopo l'elaborazione. Schermate, titoli delle finestre, testo e trascritti approvati possono raggiungere il provider online del tuo cliente.

## Accesso e test

Imposta `MACUSE_READONLY=1` per esporre solo gli strumenti di osservazione. Imposta `MACUSE_APPS=com.apple.TextEdit` o un elenco separato da virgole di bundle ID per limitare i target. Le scorciatoie e le finestre di dialogo possono comunque influenzare altre applicazioni. Per impostazione predefinita, non parte alcun ascoltatore di rete. L'opzionale [ponte privato](remote/README.md) utilizza TLS reciproco, elenchi espliciti delle app e approvazione locale per le connessioni di controllo.

```sh
bin/mac-use --selftest --vision
python3 tests/verify.py
python3 tests/sessions.py
python3 tests/network.py
python3 tests/live.py
```

I test di rete utilizzano certificati monouso e OpenSSL 3. Il test in diretta apre una finestra monouso e misura otto catture. Aggiungi `--model` dopo l'installazione di Dexter. Con Accessibilità e input abilitati, `--background` testa un clic del pulsante mentre il fixture rimane inattivo e `--input` digita nel fixture in primo piano. Esegui questi separatamente.

Per rimuovere la registrazione Codex, esegui `codex mcp remove mac-use`, ferma qualsiasi ponte, esci dal menu con **Pausa ed esci** e revoca le autorizzazioni che non ti servono più.

## Crediti

Il controllo in background, il feedback delle attività e la pausa doppia-Esc sono stati ispirati da [Freefall](https://github.com/walidboulanouar/freefall). Questo progetto è implementato indipendentemente. Modelli opzionali e dipendenze mantengono le rispettive licenze.
