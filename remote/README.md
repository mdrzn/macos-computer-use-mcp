# Collegamento privato sperimentale

Il server Linux usa bridge.py come client stdio del Mac. Non serve esporre una porta su Internet. Prima del test verificare i permessi Tailscale per autorizzare solo il nodo richiesto sulla porta TCP selezionata. Preparare Python 3.12+ e OpenSSL 3 su entrambi. Non usare con client non fidati o dati sensibili.

1. Sul Mac, da questa cartella, usare la CLI Tailscale già connessa. Creare una nuova directory personale per ogni associazione.
~~~sh
IP=$(tailscale ip -4)
python3 bridge.py identity "$HOME/.mac-use-host" --ip "$IP"
printf '%s\n' '{"mode":"read","apps":["com.apple.TextEdit"]}' > "$HOME/.mac-use-host/access.json"
~~~
2. Copiare sul server soltanto bridge.py. Sul server eseguire
~~~sh
python3 bridge.py identity "$HOME/.mac-use-client"
~~~
3. Scambiare solo i due file pubblici cert.pem tramite un canale fidato. Salvare ciascuno con il nome peer.pem nella directory dell'altro nodo. Non trasferire key.pem. Confrontare le impronte stampate durante la generazione con il risultato di python3 bridge.py fingerprint DIRECTORY su ciascun nodo.
4. Sul Mac tenere aperto il processo in primo piano e usare Ctrl+C per interromperlo.
~~~sh
python3 bridge.py serve "$HOME/.mac-use-host" --ip "$IP"
~~~
5. Sul server, impostare IP_MAC all'indirizzo Tailscale del Mac ed eseguire dalla cartella con bridge.py
~~~sh
codex mcp add mac-use-remote -- python3 "$PWD/bridge.py" proxy "$HOME/.mac-use-client" --ip "$IP_MAC"
~~~
6. Verificare status, lista degli strumenti e acquisizione di TextEdit vuoto. Per il controllo cambiare mode in control e riconnettere. Solo in questa modalità il Mac chiede AUTORIZZO per ogni connessione. Autorizzare equivale a concedere input sul desktop reale. I filtri per app non isolano gli effetti di scorciatoie, menu di sistema o finestre di dialogo. Mantenere read per tutte le prime prove.

Certificati validi 90 giorni, connessioni fino a 30 minuti, inattività 120 secondi. Un client alla volta per processo. Per altre identità usare directory e porte distinte con --port su entrambi i lati. Il file peer.pem e la policy vengono ricontrollati a ogni richiesta. Per revocare mettere in pausa, fermare il processo sul Mac e rimuovere il certificato peer.pem. Un'operazione già inviata può avere avuto effetto. Se cade il collegamento, verificare lo stato prima di riprovare. Nessun rinnovo o riavvio automatico.

Anche dopo AUTORIZZO il server parte in dry-run. Per inviare input, abilitalo nel menu MCP del Mac per 15 minuti, usa set_mode con background oppure drive e acquisisci nuovamente la finestra. L’abilitazione locale vale per tutti i client autorizzati al controllo. La pausa interrompe questa finestra temporale. Il bridge esclude focus e voice_instruction. Il client remoto può ricevere testo e immagini delle app autorizzate anche in sola lettura.
