---
title: Le app di Windows su Selvara
category: apps
keywords: [windows, exe, msi, bottles, wine, programmi, versione nativa]
settings_page: "{id}-windows-app"
related: [install-app-file.md, store.md, troubleshooting.md]
---

# Le app di Windows su Selvara

Alcuni programmi esistono solo per Windows. Selvara riesce a farne funzionare molti, e quando la stessa app esiste per Selvara stesso te la propone per prima.

{{screenshot: windows-app-store}}

## Aprire un programma Windows

1. Fai doppio clic sul file `.exe` o `.msi` che hai scaricato.
2. Leggi la finestra che si apre. Se l'app ha una versione fatta per Selvara, la finestra mostra "Questa app ha una versione fatta per SelvaraOS" e offre di aprirla nello Store; prendi quella versione: è più veloce e resta aggiornata.
3. Se non c'è una versione per Selvara, la finestra offre di aprire il file con Bottles.
4. Premi il pulsante e guarda la barra: mostra quanto è stato scaricato, quanto manca e quale passo è in corso.
5. Se il download non riesce, la finestra dice perché e offre Riprova. Niente resta installato a metà.

## Avviare il programma

1. Quando Bottles è pronto, il pulsante diventa Apri con Bottles; premilo.
2. Il programma di installazione di Windows parte in una sua finestra: clicca come faresti su Windows.
3. Apri Bottles dal Dock quando vuoi riavviare il programma; trovalo nella lista e premi Play.
4. Tieni il programma dentro Bottles: togliendo Bottles togli anche i programmi che contiene.

## Cosa aspettarti

1. La maggior parte dei programmi di tutti i giorni funziona: browser, chat, strumenti da ufficio, piccole utility e molti giochi.
2. Alcuni programmi non funzionano, soprattutto quelli che hanno bisogno di accedere a fondo al sistema, di driver speciali o di un componente anticheat. Se uno non parte, di solito non c'è rimedio; cerca una versione per Selvara nello Store.
3. I programmi Windows usano più memoria e batteria delle app fatte per Selvara, e possono apparire un po' diversi dal resto del sistema.
4. I programmi arrivati da internet possono fare qualunque cosa con i tuoi file: installa solo ciò di cui ti fidi, e lascia che il sistema ti chieda conferma prima del primo avvio.

## Se qualcosa non funziona

Se Bottles non si installa, o un programma si ferma alla prima finestra, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The offer window appears when a Windows file is opened. The Store, where the
# version made for Selvara lives, is the page captured here.
open {id}-store
wait 5
screenshot windows-app-store
```
