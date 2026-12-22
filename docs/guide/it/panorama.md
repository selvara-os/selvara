---
title: Panorama: tutte le finestre e le scrivanie
category: getting-started
keywords: [panorama, panoramica, finestre, scrivanie, trovare finestra]
settings_page: kcm_kwin_virtualdesktops
related: [window-tiling.md, desktop.md, top-bar.md]
---

# Panorama: tutte le finestre e le scrivanie

Panorama raccoglie tutte le finestre aperte in un'unica vista, così non devi più cercare quella nascosta dietro le altre. Mostra anche le tue scrivanie una accanto all'altra.

{{screenshot: panorama-shortcut}}

## Aprirlo e usarlo

1. Premi Meta+W, oppure scorri verso l'alto con tre o quattro dita sul touchpad.
2. Guarda le finestre disegnate alla loro dimensione reale e la fila delle scrivanie sopra di loro.
3. Clicca la finestra che vuoi: la vista si chiude e quella finestra viene davanti.
4. Oppure usa le frecce per passare da una finestra all'altra e Invio per aprirne una.
5. Premi Esc per chiudere Panorama senza cambiare niente.

## Spostare una finestra su un'altra scrivania

1. Apri Panorama.
2. Trascina la finestra sulla scrivania che vuoi, in cima alla vista.
3. Lasciala lì: la finestra passa a quella scrivania e Panorama resta aperto finché non lo chiudi.

## Lavorare con le scrivanie

1. Scorri a sinistra o a destra con tre o quattro dita per passare alla scrivania successiva; le finestre scorrono con le dita.
2. Oppure usa le scorciatoie delle scrivanie elencate in Impostazioni, poi Scorciatoie da tastiera.
3. Apri Impostazioni, poi Scrivanie, per aggiungere una scrivania, toglierne una o darle un nome.
4. Tieni le finestre di un lavoro su una scrivania sola: così Panorama le mostra insieme.

## Vedere solo la scrivania

1. Premi la scorciatoia Mostra scrivania, o usa l'angolo attivo se ne hai acceso uno.
2. Clicca una parte vuota della scrivania per far tornare tutte le finestre, oppure apri un'app dal Dock: le finestre tornano e l'app si apre insieme a loro.

## Da sapere

1. Panorama mostra le finestre della scrivania su cui sei; passa a un'altra scrivania per vedere le altre.
2. Anche una finestra ridotta a icona compare nella vista, e torna quando la clicchi.
3. Premere Esc lascia tutto com'era, compresa la finestra che era davanti.

## Se qualcosa non funziona

Se Panorama non mostra niente, o una finestra non si trova più, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# Panorama opens from the keyboard, and the harness needs that step before
# the overview itself can be captured.
open kcm_{id}_shortcuts
expect "Panorama"
screenshot panorama-shortcut
```
