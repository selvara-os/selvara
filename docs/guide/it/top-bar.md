---
title: La barra in alto
category: getting-started
keywords: [barra in alto, barra dei menu, orologio, batteria, icone, suono, menu dell'app]
settings_page: kcm_{id}_topbar
related: [control-center.md, island.md, spotlight.md]
---

# La barra in alto

La barra in cima allo schermo ha due compiti: mostra i menu dell'app in uso e tiene sotto controllo lo stato del computer.

{{screenshot: top-bar-on-screen}}

## Il lato sinistro

1. Clicca il nome dell'app per aprire i suoi menu. Un menu si può aprire anche da tastiera, dall'app stessa.
2. Guarda il nome cambiare quando clicchi da un'app all'altra: la barra nomina sempre l'app con la finestra davanti.

## Il lato destro

1. Clicca l'orologio per vedere le notifiche che hai perso; clicca una notifica per aprire l'app da cui è arrivata.
2. Clicca l'altoparlante per impostare il volume e l'uscita audio.
3. Clicca Wi-Fi o Bluetooth per scegliere una rete o un dispositivo senza aprire Impostazioni.
4. Clicca la batteria per vedere quanta carica resta e quanto durerà.
5. Clicca il pulsante del Control Center per arrivare agli interruttori, alla luminosità e altro.
6. Usa il pulsante degli appunti per ritrovare le ultime cose che hai copiato.

## Scegliere cosa mostra la barra

1. Apri Impostazioni, poi Barra in alto.
2. Accendi o spegni le voci: Wi-Fi, Bluetooth, percentuale della batteria, appunti, carico del processore, uso della memoria, temperatura.
3. Scegli se la barra e il Dock compaiono su tutti gli schermi o solo su quello con la finestra davanti.
4. Decidi dove compaiono i menu delle app: nella barra in alto o nella finestra dell'app.
5. Accendi o spegni l'Activity Island e scegli se deve restare sempre in vista.

{{screenshot: top-bar-settings}}

## Da sapere

1. L'orologio mostra la data quando lo clicchi, e sopra le notifiche che hai perso.
2. Un'app può nascondere la barra per un video a tutto schermo; porta il puntatore al bordo superiore e torna.
3. Le voci che accendi qui compaiono anche nel Control Center, così i due sono sempre d'accordo.

## Se qualcosa non funziona

Se la barra scompare, o una voce non fa niente, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
wait 3
screenshot top-bar-on-screen
open kcm_{id}_topbar
expect "Show in the Top Bar"
screenshot top-bar-settings
```
