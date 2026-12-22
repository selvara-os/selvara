---
title: "Privacy: cosa Selvara non invia mai"
category: privacy
keywords: [privacy, telemetria, guardia di rete, firewall, tracciamento, segnalazioni, permessi]
settings_page: kcm_{id}_privacy
related: [app-permissions.md, updates.md, phone.md]
---

# Privacy: cosa Selvara non invia mai

Selvara non ha un account, non raccoglie statistiche d'uso e non mostra pubblicità. Niente esce da questo computer se non l'hai chiesto, e ogni eccezione è scritta in un'unica pagina.

{{screenshot: privacy-page}}

## Cosa non viene mai inviato

1. Nessuna informazione su come usi il computer: nessun clic, nessun tempo, nessuna lista di app.
2. Nessuna segnalazione di errore: se un programma si ferma, una segnalazione ti viene proposta, mai inviata; la leggi e decidi, e non va da nessun'altra parte.
3. Un solo download parte da solo fin dall'inizio: le correzioni di sicurezza vengono scaricate e installate una volta al giorno, senza riavviare il computer. Puoi disattivarlo in Impostazioni, alla voce Aggiornamento software; ti chiede la password. Il controllo quotidiano degli altri aggiornamenti parte solo se lo attivi. Nessuno dei due manda informazioni su di te, anche se i server degli aggiornamenti vedono il tuo indirizzo internet, come per qualsiasi download.
4. Spotlight non invia le ricerche a un fornitore di IA. L’indice dei file resta su questo computer.

## Vedere tutto ciò che può usare la rete

1. Apri Impostazioni, poi Privacy.
2. Leggi la lista: lo Store, il browser, gli aggiornamenti software, le recensioni dello Store, il widget Meteo, il collegamento al telefono, gli aggiornamenti del software dei dispositivi.
3. Leggi accanto a ogni voce se è accesa, e spegni quello che non usi.
4. Leggi la frase semplice sopra ogni voce: dice esattamente cosa esce dal computer e quando.

## Guardia di rete

1. Trova Guardia di rete nella stessa pagina e accendila.
2. Aprila per vedere ogni collegamento fatto da ogni app: quale app, quale indirizzo, quando e quanti dati.
3. Premi Blocca accanto a un'app e non potrà più raggiungere la rete, per niente.
4. Accendi la richiesta se vuoi che ti venga chiesto la prima volta che un'app prova a collegarsi.
5. Usala per rispondere a una domanda vera: con chi parla questo programma? La lista è la risposta, e resta solo su questo computer.

## Il firewall

1. Il firewall rifiuta i collegamenti che arrivano da fuori: nessun'altra macchina della rete può aprire una porta dentro questo computer.
2. Nessuna parte del sistema aspetta collegamenti dalla rete, e la pagina Privacy lo dichiara.
3. Spegni il firewall solo se stai preparando qualcosa che deve essere raggiungibile, e riaccendilo dopo.

## Se qualcosa non funziona

Se un'app non riesce a raggiungere internet, o una pagina non si carica, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_privacy
expect "Software updates"
screenshot privacy-page
```
