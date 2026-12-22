---
title: Condividere lo schermo
category: connections
keywords: [condivisione schermo, videochiamata, discord, zoom, teams, riunione, presentare]
settings_page: kcm_{id}_privacy
related: [app-permissions.md, external-displays.md, privacy.md]
---

# Condividere lo schermo

In una videochiamata puoi mostrare una finestra o tutto lo schermo. Selvara lo chiede ogni volta, così niente viene mostrato per sbaglio.

## Condividere in una chiamata

1. Avvia la chiamata nell'app che usi, per esempio un browser, Discord o un'app di riunioni.
2. Premi il suo pulsante per condividere lo schermo.
3. Si apre una finestra del sistema con le tue finestre disegnate in piccolo, più una voce per tutto lo schermo.
4. Scegli la finestra che vuoi mostrare, o tutto lo schermo.
5. Premi Condividi. Le altre persone vedono solo quello che hai scelto.
6. Un piccolo simbolo compare nella barra in alto mentre lo schermo è condiviso.

## Smettere di condividere

1. Clicca il simbolo nella barra in alto mentre la condivisione è attiva.
2. Premi Interrompi condivisione. La chiamata continua; si ferma solo l'immagine.
3. Chiudere la finestra condivisa o uscire dalla chiamata la ferma comunque.

## Condividere in sicurezza

1. Condividi una finestra invece di tutto lo schermo: il resto della scrivania resta privato, e così le notifiche che compaiono altrove.
2. Chiudi quello che non vuoi far vedere prima di premere Condividi, nella finestra che condividi.
3. Scegli Non consentire se hai premuto per sbaglio: l'app non può vedere niente.
4. Leggi cosa può fare l'app in Impostazioni, poi Privacy, alla voce registrazione dello schermo; vedi [I permessi delle app](app-permissions.md).

{{screenshot: screen-share-permissions}}

## Da sapere

1. Condividere una finestra continua a funzionare se la sposti o la ridimensioni durante la chiamata.
2. Le persone in chiamata vedono quella finestra com'è, compreso quello che si apre sopra di essa.
3. La condivisione si ferma da sola se l'app viene chiusa o la chiamata finisce.
4. Mentre condividi, il simbolo nella barra in alto dice anche quale finestra sta uscendo.

## Se qualcosa non funziona

Se la lista delle finestre resta vuota, o gli altri vedono un'immagine nera, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The chooser appears from inside the calling app; the permission page that
# governs it is the stable page for this guide.
open kcm_{id}_privacy
wait 5
screenshot screen-share-permissions
```
