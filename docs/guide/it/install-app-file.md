---
title: Installare un'app da un file
category: apps
keywords: [deb, appimage, download, installare, file, password, solo esecuzione]
settings_page: "{id}-install-file"
related: [store.md, windows-apps.md, app-permissions.md]
---

# Installare un'app da un file

A volte l'app che vuoi è un file scaricato da un sito, non una pagina dello Store. Fai doppio clic: una finestra spiega che cosa è il file e fa il lavoro per te.

{{screenshot: install-file-start}}

## Prima di iniziare

1. Scarica il file con il browser e lascialo in Download.
2. Controlla da dove arriva: installa solo file presi dal sito di chi fa l'app o da un sito di cui ti fidi.
3. Fai doppio clic sul file in Download, o nell'app File.

## Cosa ti dice la finestra

1. Leggi la prima riga: dice che tipo di file è, per esempio un'app per questo sistema, un'app che funziona da sola, o un file per Windows.
2. Leggi il nome e la versione, e quanto spazio occupa.
3. Se il file è stato fatto per un altro tipo di computer, la finestra lo dice e non offre niente da installare.
4. Premi Installa. Il sistema chiede la tua password, perché un'app diventa parte del computer.
5. Segui la barra finché dice che l'app è installata, poi premi Apri o cerca l'app nella griglia di tutte le app.

## App che funzionano da sole

1. Quando il file è un'app unica che funziona da sola, la finestra offre Installa o Solo esecuzione.
2. Installa mette l'app nella tua cartella Applicazioni e la aggiunge alla griglia di tutte le app, con la sua immagine.
3. Solo esecuzione la apre una volta, senza tenerla; usa questa scelta per provare un'app prima di decidere.
4. Un'app installata si toglie dallo Store, in Installate.

## Un file per Windows

1. Quando il file è un programma Windows, la finestra offre una versione fatta per Selvara se esiste; quella versione arriva dallo Store e resta aggiornata.
2. Quando non esiste una versione per Selvara, la finestra offre di aprire il file con Bottles; vedi [Le app di Windows su Selvara](windows-apps.md).
3. La prima volta che apri un programma arrivato da internet, una finestra ti chiede conferma, perché un programma così può fare qualunque cosa sui tuoi file.

## Se qualcosa non funziona

Se la finestra dice che il file non si può installare, o non succede niente quando premi Installa, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The window appears when a file is opened; the harness needs the fixtures
# of tests/install-file/make-fixtures.sh on the guest before this screenshot.
open {id}-install-file
wait 3
screenshot install-file-start
```
