---
title: Activity Island
category: getting-started
keywords: [island, in riproduzione, musica, timer, volume, notifiche, media]
settings_page: kcm_{id}_topbar
related: [top-bar.md, control-center.md, no-sound-no-wifi.md]
---

# Activity Island

L'Island sta al centro della barra in alto. Mostra cosa stai ascoltando e cosa sta succedendo, e resta fuori dai piedi quando non serve.

{{screenshot: island-in-top-bar}}

## Leggerla a colpo d'occhio

1. Guarda la piccola pillola nella barra: mostra l'app che sta suonando e un breve segno del suo stato.
2. Guardala aprirsi da sola quando succede qualcosa: il volume cambia, la traccia cambia, un timer finisce o arriva una notifica.
3. Lasciala stare e dopo qualche secondo torna alla pillola.

## Usare il lettore

1. Clicca l'Island per aprire la vista del lettore.
2. In alto leggi la copertina, il titolo e l'artista, sotto l'avanzamento della traccia.
3. Premi play o pausa al centro; i pulsanti in alto a destra aprono i testi e la coda.
4. Premi "Apri lettore" per portare davanti l'app che sta suonando.
5. Clicca la piccola icona dell'app di origine per vedere da dove arriva il suono.
6. Usa i pulsanti laterali per il Mixer del volume, Keep Awake, il Timer e il Calendario.

## Più suoni insieme

1. Apri il menu "altro" nella vista del lettore mentre due app stanno suonando.
2. Scegli "Automatico" per seguire l'app che è partita per ultima, oppure indica un'app per nome.
3. La tua scelta resta finché quell'app si ferma o sparisce; poi l'Island torna ad Automatico.
4. L'icona di origine mostra sempre quale app sta comandando.

## Scegliere come si comporta

1. Apri Impostazioni, poi Barra in alto.
2. Spegni "Mostra l'Activity Island" per toglierla; il suono e le notifiche continuano a funzionare.
3. Accendi "Mostra sempre l'Activity Island" per tenerla in vista mentre una finestra è a tutto schermo.
4. Scegli l'aspetto Fluttuante o Agganciata per intonarla al resto della barra.

{{screenshot: island-settings}}

## Se qualcosa non funziona

Se l'Island non mostra il suono mentre la musica va, o non si richiude, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
wait 3
screenshot island-in-top-bar
open kcm_{id}_topbar
expect "Always show the Activity Island"
screenshot island-settings
```
