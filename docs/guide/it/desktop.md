---
title: La tua scrivania a colpo d'occhio
category: getting-started
keywords: [scrivania, sfondo, barra in alto, dock, finestre, primi passi, da dove iniziare]
settings_page: kcm_landingpage
related: [dock.md, top-bar.md, widgets.md, troubleshooting.md]
---

# La tua scrivania a colpo d'occhio

La tua scrivania ha tre parti: la barra in alto, la fila di icone in basso e le finestre nel mezzo. Tutto quello che fai parte da una di queste.

{{screenshot: desktop-overview}}

## Cosa c'è e dove

1. Guarda in alto a sinistra: la barra mostra il nome dell'app in uso e i suoi menu.
2. Guarda in alto a destra: lì ci sono l'orologio, il suono, il Wi-Fi, la batteria e il Control Center.
3. Guarda al centro della barra: l'Activity Island mostra cosa stai ascoltando e cosa è appena successo.
4. Guarda in basso: il Dock contiene le tue app, la cartella Download e il Cestino.

## Aprire un'app

1. Clicca la sua icona nel Dock. Un puntino sotto l'icona significa che l'app è già aperta.
2. Oppure premi Meta+Spazio, scrivi il nome dell'app e premi Invio. Questo è Spotlight.
3. Oppure clicca la prima icona a sinistra del Dock per aprire la griglia di tutte le app che hai.

## Passare da una finestra all'altra

1. Clicca una finestra per portarla davanti.
2. Premi Alt+Tab per tornare alla finestra che usavi prima.
3. Premi Meta+W per vedere insieme tutte le finestre e tutte le scrivanie, poi clicca quella che vuoi. Questo è Panorama.

## Mettere le tue cose sulla scrivania

1. Trascina un file dall'app File sulla scrivania per tenerne una copia lì.
2. Clicca con il tasto destro su una parte vuota della scrivania per cambiare lo sfondo, aggiungere un widget o aprire una nuova finestra.
3. Trascina un file sull'icona di un'app nel Dock per aprire quel file con quell'app.

## Rendila come vuoi tu

1. Apri Impostazioni, poi Aspetto, per scegliere chiaro o scuro e il colore principale.
2. Apri Impostazioni, poi Dock e Launcher, per spostare il Dock, nasconderlo o cambiarne la dimensione.
3. Apri Impostazioni, poi Sfondo, per mettere una tua foto dietro le finestre.

{{screenshot: desktop-appearance-page}}

Niente di quello che cambi qui richiede un riavvio: la scrivania si aggiorna subito.

## Se qualcosa non funziona

Se lo schermo resta nero, o una finestra non risponde, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
wait 3
screenshot desktop-overview
open kcm_{id}_appearance
expect "Light or dark"
screenshot desktop-appearance-page
```
