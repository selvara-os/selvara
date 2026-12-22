---
title: I widget sulla scrivania
category: personalisation
keywords: [widget, orologio, calendario, meteo, note, timer, calcolatrice, monitor di sistema]
settings_page: kcm_{id}_personalisation
related: [desktop.md, appearance.md, control-center.md]
---

# I widget sulla scrivania

Un widget è un piccolo pannello sulla scrivania che mostra una cosa a colpo d'occhio: l'ora in un'altra città, il calendario, la memoria in uso.

## Aggiungerne uno

1. Clicca con il tasto destro su una parte vuota della scrivania.
2. Scegli Modifica widget.
3. Guarda la galleria: Orologio, Orologio mondiale, Calendario, Meteo, Note, Promemoria, In riproduzione, Monitor di sistema, Batterie, Timer e cronometro, Spazio su disco, Foto, Calcolatrice.
4. Trascina sulla scrivania quello che vuoi, oppure clicca Aggiungi.
5. Trascinalo dove lo vuoi, e trascina il suo angolo per cambiarne la dimensione.

## Impostarlo

1. Clicca un widget con il tasto destro e scegli le sue impostazioni.
2. Per Orologio mondiale, aggiungi le città che ti interessano.
3. Per Calendario, scegli se mostrare il mese, i prossimi eventi o entrambi.
4. Per Foto, scegli la cartella da mostrare; cambia immagine ogni tanto.
5. Per Monitor di sistema, scegli cosa mostrare: processore, memoria o temperatura.
6. Aggiungi due volte lo stesso widget quando te ne servono due, per esempio due Note con testi diversi.

## L'unico widget che usa la rete

1. Meteo è l'unico widget che va online.
2. Niente viene scaricato finché non lo aggiungi, e chiede una città che scegli tu: la posizione non viene mai rilevata.
3. Apri Impostazioni, poi Privacy, per leggere quale servizio usa e per spegnere il widget.

{{screenshot: widgets-personalisation}}

## Toglierne uno

1. Clicca il widget con il tasto destro e scegli Rimuovi, oppure apri Modifica widget e clicca la piccola x sul widget.
2. Nient'altro viene toccato: l'app o l'informazione resta dov'era.

## Da sapere

1. I widget restano dove li metti e tengono la loro dimensione dopo un riavvio.
2. Un widget che mostra dati di un'app cambia quando cambia l'app; non lo aggiorni mai a mano.
3. Se usi più di una scrivania, gli stessi widget compaiono su tutte, negli stessi posti.

## Se qualcosa non funziona

Se un widget manca, o non mostra niente, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The widget gallery opens from the desktop menu; the Personalisation page
# that holds the widget options is captured here.
open kcm_{id}_personalisation
wait 5
screenshot widgets-personalisation
```
