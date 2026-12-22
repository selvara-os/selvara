---
title: Scorciatoie Linux o macOS
category: personalisation
keywords: [scorciatoie, tastiera, macos, linux, tasto comando, tasto super, copia incolla, cambiare]
settings_page: kcm_{id}_shortcuts
related: [spotlight.md, window-tiling.md, appearance.md]
---

# Scorciatoie Linux o macOS

La stessa combinazione di tasti può significare cose diverse su sistemi diversi. Selvara ti fa scegliere il set che le tue dita già conoscono.

{{screenshot: shortcuts-page}}

## Scegliere uno schema

1. Apri Impostazioni, poi Scorciatoie da tastiera.
2. Scegli **Linux** se vieni da Windows o Linux: Ctrl per copiare, incollare, salvare e gli altri comandi delle app; Super per il sistema, come Spotlight, Panorama e l'affiancamento.
3. Scegli **macOS** se vieni da un Mac: il tasto accanto alla barra spaziatrice fa da Comando, così il pollice arriva a copiare, incollare, salvare, chiudere e a Spotlight esattamente dove era abituato.
4. Chiudi la finestra: il cambio vale subito e resta dopo un riavvio.

## Cosa cambia con macOS

1. Copia, incolla, taglia, annulla, salva, chiudi, esci e nuova scheda passano tutti sotto il tasto accanto alla barra spaziatrice.
2. Spotlight risponde a Cmd+Spazio invece di Meta+Spazio.
3. Il tasto Super tiene le sue azioni di sistema, così non si perde niente.
4. Alcune combinazioni non possono essere identiche a quelle di un Mac perché la tastiera non lo è; la pagina elenca quelle che si comportano diversamente, come il cambio finestra e il salto all'inizio o alla fine della riga.
5. Le finestre si chiudono, si riducono e si ingrandiscono a sinistra con lo schema macOS e a destra con quello Linux; puoi anche scegliere il lato da solo.

## Cercare una scorciatoia

1. Resta nella pagina e scorri la lista: ogni azione ha i suoi tasti accanto.
2. Usa il campo di ricerca in alto per trovare un'azione per nome.
3. Clicca una scorciatoia e premi i tasti che vuoi per darle una nuova combinazione.
4. Premi il pulsante accanto per tornare ai tasti standard.
5. Il sistema rifiuta una combinazione già usata da un'altra azione, e ti dice quale.

## Se qualcosa non funziona

Se una combinazione non fa niente, o due azioni rispondono agli stessi tasti, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_shortcuts
expect "Linux"
screenshot shortcuts-page
```
