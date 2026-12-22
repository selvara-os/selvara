---
title: Il Dock
category: getting-started
keywords: [dock, icone, app, ingrandimento, cestino, download, badge, volume]
settings_page: kcm_{id}_dock
related: [desktop.md, island.md, window-tiling.md]
---

# Il Dock

Il Dock è la fila di icone in fondo allo schermo. Apre le app, mostra quali sono in esecuzione e tiene i file che usi di più.

{{screenshot: dock-on-screen}}

## Aprire le app e seguirle

1. Clicca un'icona per aprire l'app. Un puntino sotto l'icona resta finché l'app è aperta.
2. Passa il puntatore su un'icona per vedere il nome dell'app sopra il Dock e una piccola anteprima delle sue finestre.
3. Clicca un'icona con il tasto destro per vedere tutte le finestre di quell'app, per tenerla nel Dock o per chiuderla.
4. Guarda il badge su un'icona: un numero significa che l'app ha qualcosa per te, come messaggi in attesa.

## Cambiare cosa c'è nel Dock

1. Apri la griglia di tutte le app dalla prima icona a sinistra.
2. Trascina un'app dalla griglia sul Dock e lasciala dove la vuoi.
3. Trascina un'icona verso l'alto e fuori dal Dock per toglierla dal Dock soltanto: l'app resta sul computer.
4. Trascina una cartella, per esempio Download, sulla parte destra del Dock per tenerla lì.
5. Trascina un file su un'icona per aprire quel file con quell'app.

## Il suono, dal Dock

1. Scorri in su o in basso sopra un'icona: solo quell'app diventa più forte o più piano, e una piccola barra mostra il livello sopra l'icona.
2. Clicca l'icona con il tasto centrale per silenziare quell'app e clicca di nuovo per riattivare il suono.
3. Un piccolo badge scuro su un'icona significa che l'app sta suonando; si ferma quando l'app mette in pausa.

## Rendere il Dock come vuoi

1. Apri Impostazioni, poi Dock e Launcher.
2. Attiva "Nascondi e mostra automaticamente il Dock" per tenere libero lo schermo; il Dock torna quando il puntatore arriva al bordo inferiore.
3. Scegli la dimensione, l'ingrandimento e la posizione del Dock: in basso, a sinistra o a destra.
4. Scegli come appaiono chiudi, riduci a icona e ingrandisci nei pulsanti delle finestre, e cosa fa un doppio clic sulla barra del titolo.

{{screenshot: dock-settings}}

## Se qualcosa non funziona

Se un'icona non fa niente, o il Dock non compare, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
wait 3
screenshot dock-on-screen
open kcm_{id}_dock
expect "Dock look"
screenshot dock-settings
```
