---
title: Giochi con Steam e Proton
category: gaming
keywords: [steam, proton, giochi, controller, gaming, giochi windows, prestazioni]
settings_page: "{id}-store"
related: [drivers.md, power-profiles.md, install-app-file.md]
---

# Giochi con Steam e Proton

Steam funziona qui, e la maggior parte dei giochi per Windows funziona tramite Proton, la parte di Steam che li fa girare su Selvara.

{{screenshot: gaming-store}}

## Installare Steam e accedere

1. Apri lo Store e cerca Steam.
2. Premi Installa e aspetta la barra; Steam compare nella griglia di tutte le app.
3. Apri Steam e accedi con il tuo account, oppure creane uno.
4. Apri Impostazioni dentro Steam, poi Download, e scegli un disco con abbastanza spazio libero; vedi [Spazio e dischi](storage.md) per trovarne uno.

## Accendere Proton per i giochi Windows

1. In Steam apri Impostazioni, poi Compatibilità.
2. Accendi "Abilita Steam Play per tutti gli altri titoli".
3. Lascia selezionata la versione consigliata di Proton: è quella provata per funzionare meglio.
4. Torna alla tua libreria: i giochi Windows che possiedi ora si possono installare e giocare.
5. Se un gioco si comporta male, apri le sue proprietà, poi Compatibilità, e scegli una versione specifica di Proton solo per quel gioco.

## Giocare comodo

1. Passa al profilo Prestazioni mentre giochi, e torna a Bilanciato dopo; vedi [Profili di alimentazione e batteria](power-profiles.md).
2. Metti il gioco a tutto schermo: così la scheda grafica lo disegna direttamente, ed è più fluido.
3. Collega un controller con il cavo o con il Bluetooth; quasi tutti i controller vengono riconosciuti appena collegati.
4. Aggiorna il driver grafico quando Selvara lo propone, perché i driver nuovi spesso sistemano un gioco; vedi [Driver grafici e hardware](drivers.md).

## Cosa aspettarti

1. La maggior parte dei giochi funziona, compresi quelli recenti; alcuni no.
2. I giochi con un componente anticheat spesso rifiutano di partire, perché qui non funziona; da parte tua non c'è niente da fare.
3. Un gioco può andare più lento che su Windows sullo stesso computer, soprattutto se è vecchio; abbassa le impostazioni grafiche del gioco se scatta.
4. I giochi per Windows che installi fuori da Steam passano da Bottles; vedi [Le app di Windows su Selvara](windows-apps.md).

## Se qualcosa non funziona

Se un gioco non parte, o scatta molto, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open {id}-store
wait 6
screenshot gaming-store
```
