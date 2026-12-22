---
title: Control Center
category: getting-started
keywords: [control center, wi-fi, bluetooth, volume, luminosità, focus, luce notturna, risparmio]
settings_page: kcm_{id}_topbar
related: [top-bar.md, wifi.md, bluetooth.md, power-profiles.md]
---

# Control Center

Il Control Center è il pannello di interruttori che raggiungi dall'alto a destra dello schermo. La maggior parte delle modifiche di una giornata parte da qui.

## Aprirlo

1. Clicca il pulsante del Control Center all'estremità destra della barra in alto. È quello con due interruttori.
2. Clicca fuori dal pannello, o premi Esc, per chiuderlo.

## Cosa c'è dentro

1. Wi-Fi e Bluetooth: clicca una voce per accenderli o spegnerli; clicca la freccia per scegliere una rete o un dispositivo.
2. La modalità aereo spegne tutte le radio insieme.
3. I cursori della luminosità e del volume regolano lo schermo e gli altoparlanti.
4. La voce chiaro e scuro cambia l'aspetto di tutto il sistema in un colpo.
5. Focus ferma le notifiche che ti interrompono e può far passare le persone che scegli.
6. Risparmio energetico e la voce del profilo decidono tra risparmiare la batteria e andare alla massima velocità; vedi [Profili di alimentazione e batteria](power-profiles.md).
7. Luce notturna scalda i colori la sera.
8. Registrazione schermo e Drop compaiono qui quando servono.

## Metterlo come vuoi tu

1. Scorri fino in fondo al pannello e apri la modalità di modifica.
2. Trascina in alto le voci che usi di più.
3. Togli le voci che non tocchi mai.
4. Fissa una voce nella barra in alto quando la vuoi a un clic di distanza.

{{screenshot: control-center-topbar-settings}}

## Da sapere

1. Ogni voce fa lo stesso della pagina di Impostazioni a cui appartiene, quindi puoi usare l'una o l'altra.
2. I cursori rispondono alle frecce: clicca un cursore e premi le frecce per passi piccoli.
3. Spegnere Wi-Fi o Bluetooth da qui è come spegnerli in Impostazioni, e restano spenti dopo un riavvio.

## Se qualcosa non funziona

Se una voce non fa niente, o il pannello non si apre, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The panel opens with a click on the Control Center button in the bar, and
# the harness needs that step before the panel itself can be captured.
open kcm_{id}_topbar
expect "Show in the Top Bar"
screenshot control-center-topbar-settings
```
