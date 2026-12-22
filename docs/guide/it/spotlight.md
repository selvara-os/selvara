---
title: La ricerca Spotlight
category: getting-started
keywords: [spotlight, cerca, trovare, app, file, impostazioni, calcolatrice, tastiera]
settings_page: kcm_baloofile
related: [desktop.md, shortcut-schemes.md]
---

# La ricerca Spotlight

Spotlight trova un'app, un file, una pagina di impostazioni o un calcolo senza aprire altro. Una combinazione di tasti e scrivi.

## Trovare qualcosa

1. Premi Meta+Spazio. Con le scorciatoie macOS attive è Cmd+Spazio; vedi [Scorciatoie Linux o macOS](shortcut-schemes.md).
2. Scrivi una parte del nome dell'app, del file o della pagina di impostazioni che vuoi. La lista si restringe mentre scrivi.
3. Premi le frecce su e giù per scorrere i risultati, poi Invio per aprire quello scelto.
4. Premi Esc per chiudere Spotlight senza aprire niente.

## Cosa cerca

1. Scrivi un calcolo come 24*7 e la risposta compare come primo risultato.
2. Scrivi una misura come 12 km in miglia per convertirla.
3. Scrivi il nome di una pagina di impostazioni, per esempio Bluetooth, per aprirla.
4. Scrivi l'inizio di una nota, di un promemoria o di un evento per arrivarci.
5. Scrivi parole contenute in un file per trovarlo dal contenuto, se la ricerca nei file è attiva.

## Ricerca nei file

1. Apri Impostazioni, poi Ricerca nei file.
2. Qui puoi scegliere se indicizzare il contenuto dei file. L’indice resta sul computer.

{{screenshot: spotlight-settings}}

## Da sapere

1. Spotlight ricorda l'ultima app che hai aperto da lì, così una ricerca ripetuta richiede meno lettere.
2. Premi Tab per spostare l'evidenza dal campo di ricerca ai risultati.
3. Un risultato che porta il nome di una pagina di impostazioni apre quella pagina, non la finestra principale di un'app.

## Se qualcosa non funziona

Se Spotlight non si apre, o un file che conosci manca dai risultati, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# Spotlight opens from the keyboard, and the harness needs that step before
# the window itself can be captured; the settings page is captured here.
open kcm_baloofile
expect "File Search"
screenshot spotlight-settings
```
