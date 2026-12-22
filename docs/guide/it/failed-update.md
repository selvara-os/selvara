---
title: Un aggiornamento non portato a termine
category: troubleshooting
keywords: [aggiornamento fallito, riavvio, anello, ripristino, niente è cambiato, errore, bloccato]
settings_page: kcm_{id}_updates
related: [updates.md, rings.md, troubleshooting.md]
---

# Un aggiornamento non portato a termine

Un aggiornamento che si ferma lascia il computer com'era: il messaggio dice "Niente è cambiato" quando nulla resta fatto a metà. Ecco cosa fare, in ordine.

## Leggi prima il messaggio

1. Apri Impostazioni, poi Aggiornamento software, e trova la voce che non è riuscita.
2. Leggi la riga sotto: dice in parole semplici se qualcosa è cambiato e cosa fare adesso.
3. Premi Mostra dettagli, poi Copia dettagli, se vuoi tenere la lista esatta per chiedere aiuto dopo.
4. Premi Riprova una volta. Un problema di rete risolto aspettando è il caso più comune.

{{screenshot: failed-update-updates-page}}

## Se il problema era internet

1. Controlla di essere online: apri una pagina nel browser.
2. Se non lo sei, collegati di nuovo a una rete; vedi [Collegarsi a una rete Wi-Fi](wifi.md).
3. Premi Riprova.

## Se l'aggiornamento si è fermato durante l'installazione

1. Lascia la finestra aperta finché non finisce da sola; il sistema completa o ferma il lavoro e dice quale.
2. Riavvia quando richiesto, poi apri Impostazioni, poi Aggiornamento software, per vedere lo stato.
3. Se propone di nuovo lo stesso aggiornamento, prendilo: il primo tentativo non ha lasciato niente.

## Se dopo il computer non parte

Segui i passi di [Il computer non parte o lo schermo resta nero](troubleshooting.md); l'Anello più recente è quello fatto subito prima di questo aggiornamento.

## Dopo

1. Apri Anelli e controlla che l'Anello fatto prima dell'aggiornamento ci sia; vedi [Anelli: tornare indietro nel tempo](rings.md).
2. Aspetta la prossima Correzione rapida di Selvara: un problema così si sistema lì, e si installa in pochi secondi.
3. Leggi le note dell'aggiornamento che stavi installando: spesso nominano il caso che non è riuscito.

## Se qualcosa non funziona

Se il computer non parte nemmeno da un Anello, gli ultimi passi della [procedura di avvio](troubleshooting.md) lo coprono.

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_updates
expect "Check Now"
screenshot failed-update-updates-page
```
