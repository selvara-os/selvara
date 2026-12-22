---
title: I permessi delle app
category: apps
keywords: [permessi, privacy, fotocamera, microfono, schermo, file, posizione, chiedi prima]
settings_page: kcm_{id}_privacy
related: [privacy.md, screen-sharing.md, store.md]
---

# I permessi delle app

Un'app che ha bisogno della fotocamera, del microfono o dei tuoi file te lo chiede prima. Puoi vedere e cambiare tutte le risposte in un unico posto.

## La prima volta che un'app chiede

1. Usa l'app nel modo che richiede il permesso, per esempio avvia una videochiamata.
2. Si apre una finestra con il nome dell'app e cosa vuole usare.
3. Scegli Consenti o Non consentire. L'app non può usarlo finché non dici di sì.
4. Se scegli Consenti, un piccolo simbolo compare nella barra in alto mentre la fotocamera o il microfono sono in uso, così sai sempre quando sei visto o ascoltato.

## Vedere e cambiare le risposte

1. Apri Impostazioni, poi Privacy.
2. Scegli cosa vuoi controllare: la fotocamera, il microfono, la registrazione dello schermo, i file e le cartelle, oppure la tua posizione.
3. Leggi la lista delle app: ognuna mostra se può usare quella cosa.
4. Spegni un'app per toglierle il permesso subito; l'app lo chiederà di nuovo la prossima volta che le serve.
5. Spegni tutto quello che non riconosci. Niente si rompe: l'app chiede di nuovo quando viene usata.

## Cosa applica il sistema

1. Per le app dello Store la scelta è applicata dal sistema stesso: un'app che hai spento non può arrivare alla fotocamera, al microfono, ai tuoi file o allo schermo.
2. Per le app installate da un file il sistema applica quello che può e la pagina lo dice chiaramente per ogni tipo.
3. La condivisione dello schermo viene chiesta ogni volta, con la lista delle tue finestre tra cui scegliere; vedi [Condividere lo schermo](screen-sharing.md).

{{screenshot: permissions-list}}

## Da sapere

1. Chiudere un'app o rimuoverla porta via i suoi permessi; non resta niente dietro.
2. Una risposta che hai dato resta finché non la cambi: l'app non viene interrogata di nuovo a ogni avvio.
3. Quando un'app ha bisogno di un file fuori dalle tue cartelle solite, una finestra ti chiede di sceglierlo, e viene condiviso solo il file che scegli.

## Se qualcosa non funziona

Se un'app continua a chiedere, o non vede un file che hai permesso, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_privacy
expect "Applications you install"
screenshot permissions-list
```
