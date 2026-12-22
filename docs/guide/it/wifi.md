---
title: Collegarsi a una rete Wi-Fi
category: connections
keywords: [wi-fi, wireless, rete, internet, password, rete nascosta, modalità aereo]
settings_page: kcm_networkmanagement
related: [control-center.md, no-sound-no-wifi.md, printers.md]
---

# Collegarsi a una rete Wi-Fi

Ti colleghi una volta e il computer ricorda la rete. La maggior parte delle reti domestiche richiede solo una password; scuole e luoghi di lavoro possono usare un metodo di accesso diverso.

## Collegarsi

1. Clicca il simbolo del Wi-Fi all'estremità destra della barra in alto, o la voce Wi-Fi nel Control Center.
2. Accendi il Wi-Fi se è spento.
3. Leggi la lista delle reti intorno a te; ognuna mostra un lucchetto se serve una password.
4. Clicca il nome della tua rete.
5. Scrivi la password e premi Connetti. Il simbolo nella barra si riempie appena sei online.
6. Da ora il computer si collega da solo a questa rete quando è nel raggio.

## Una rete che non compare

1. Clicca il simbolo del Wi-Fi, poi Altra rete.
2. Scrivi il nome esatto della rete.
3. Scegli la protezione che usa la tua rete, scrivi la password e premi Connetti.

## Una rete che chiede un nome e una password

1. Scuole e luoghi di lavoro possono usare una rete aziendale invece di una password condivisa. Apri le impostazioni avanzate della rete e scegli il metodo di autenticazione indicato dalla tua organizzazione, per esempio PEAP, TTLS o TLS.
2. Inserisci i dati solo nei campi che li descrivono. Per esempio, la tua organizzazione può darti un nome utente e una password, oppure un certificato client al posto della password.
3. Se l'organizzazione fornisce un certificato o il nome del server, usa questi dati per verificare la rete. Non disattivare il controllo dei certificati e non accettare un certificato inatteso solo per riuscire a collegarti.
4. Se non sai quale metodo o certificato usare, chiedi all'amministratore di rete della scuola o del luogo di lavoro prima di inserire i tuoi dati.
5. Se dopo il collegamento si apre una pagina di accesso, controlla che appartenga alla rete a cui volevi collegarti prima di inserire altri dati.

{{screenshot: wifi-settings}}

## Gestire le reti che conosci

1. Apri Impostazioni, poi Wi-Fi e Internet.
2. Leggi i dettagli della rete su cui sei: la velocità e l'indirizzo.
3. Premi Dimentica su una rete a cui non vuoi più che il computer si colleghi da solo.
4. Sposta una rete in alto nella lista per collegarti prima a quella quando ce ne sono diverse.
5. Accendi la modalità aereo nel Control Center per scollegare tutto insieme, per esempio in aereo.

## Da sapere

1. Il computer ricorda ogni rete a cui ti sei collegato e si ricollega senza chiedere.
2. Una rete senza lucchetto non chiede una password, ma non è privata: chiunque sia vicino può leggerla.
3. Wi-Fi e cavo di rete lavorano insieme: quando il cavo è collegato, si usa quello.

## Se qualcosa non funziona

Se non compare nessuna rete, o la password viene rifiutata, vedi [Niente audio o niente Wi-Fi](no-sound-no-wifi.md). Se la rete va sugli altri dispositivi e questo computer no, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_networkmanagement
wait 6
screenshot wifi-settings
```
