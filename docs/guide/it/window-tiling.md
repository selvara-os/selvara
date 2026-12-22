---
title: Affiancare e incastrare le finestre
category: getting-started
keywords: [finestre, affiancare, incastrare, metà, quarti, terzi, affiancamento automatico, tastiera]
settings_page: kcm_{id}_dock
related: [panorama.md, shortcut-schemes.md, external-displays.md]
---

# Affiancare e incastrare le finestre

Due finestre una accanto all'altra riempiono meglio uno schermo di una sola. Selvara le sistema per te: trascina una finestra su un bordo e prende metà schermo.

## Incastrare con il puntatore

1. Trascina una finestra per la barra del titolo sul bordo sinistro o destro dello schermo.
2. Lascia andare quando compare un'anteprima sfumata della metà che vuoi: la finestra la riempie.
3. Trascina una finestra su un angolo per prendere un quarto dello schermo.
4. Riporta una finestra al centro, o sul bordo superiore, per farla tornare a piena dimensione.

## Incastrare dal menu della finestra

1. Passa il puntatore sul pulsante di ingrandimento, quello verde.
2. Scegli dal menu che compare una metà, un quarto o un terzo dello schermo.
3. Guarda l'anteprima prima di lasciare: mostra esattamente dove andrà la finestra.

## Affiancamento automatico, se lo vuoi

1. Apri Impostazioni, poi Dock e Launcher, oppure usa la voce del Control Center, e accendi l'affiancamento automatico.
2. Ogni nuova finestra prende il suo posto in una griglia e non si sovrappone mai a un'altra.
3. Sposta una finestra per scambiarla con la vicina; trascina il suo bordo per farla più grande o più piccola.
4. Spegnilo quando vuoi che le finestre tornino a sovrapporsi come al solito.

## Con la tastiera

1. Usa le scorciatoie delle finestre per mandare la finestra attiva sulla metà sinistra o destra, su un angolo o a tutto schermo.
2. Usa le scorciatoie di spostamento per saltare da una finestra affiancata all'altra senza il mouse.
3. Le combinazioni esatte seguono il tuo schema: Super con le scorciatoie Linux, Cmd con quelle macOS. Sono tutte elencate in Impostazioni, poi Scorciatoie da tastiera.

{{screenshot: tiling-shortcuts}}

## Se qualcosa non funziona

Se una finestra non si incastra, o finisce sullo schermo sbagliato, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_shortcuts
expect "Panorama"
screenshot tiling-shortcuts
```
