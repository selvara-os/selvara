---
title: "Anelli: tornare indietro nel tempo"
category: system
keywords: [anelli, istantanee, ripristino, annullare, menu di avvio, recupero]
settings_page: kcm_{id}_rings
related: [updates.md, failed-update.md, backups.md]
---

# Anelli: tornare indietro nel tempo

Un Anello è un'immagine salvata del sistema, presa prima che qualcosa di importante lo cambi. Se un aggiornamento o un driver si rivelano un problema, torni all'Anello di dieci minuti prima e il computer è com'era.

{{screenshot: rings-window}}

## Guardare i tuoi Anelli

1. Apri Anelli dalla griglia di tutte le app, oppure da Impostazioni, poi Anelli.
2. La finestra mostra gli Anelli come gli anelli di un tronco: il più nuovo è all'esterno.
3. Clicca un Anello, o muoviti con le frecce, per selezionarlo.
4. Leggi accanto al tronco quando è stato fatto, perché ("Prima di un aggiornamento", "Prima di installare un driver", "Fatto da te") e cosa è cambiato dopo.
5. Gli Anelli verdi vengono da un aggiornamento, quelli nel tuo colore principale dalle tue mani, quelli grigi da tutto il resto.

## Farne uno tu

1. Premi Nuovo Anello nella barra degli strumenti prima di provare qualcosa di cui non sei sicuro.
2. Scrivi una nota per riconoscerlo dopo, per esempio "Prima del nuovo driver della stampante".
3. Conferma: richiede pochi secondi e uno spazio che non ti mancherà.

## Tornare a un Anello

1. Seleziona l'Anello che vuoi e premi Torna a questo Anello.
2. Leggi la conferma: il computer si riavvia, i file nella tua cartella personale restano esattamente come sono, le app installate dopo quell'Anello vengono rimosse, e prima viene fatto un Anello del computer com'è adesso così puoi tornare qui.
3. Conferma e inserisci la tua password.
4. Un avviso dice che il sistema tornerà indietro al riavvio: premi Riavvia ora, oppure Annulla per pensarci ancora.
5. Dopo il riavvio il computer è com'era a quell'Anello.

## Recuperare un solo file

1. Seleziona un Anello e premi Recupera file.
2. Sfoglia i file di sistema di quell'Anello come erano; sono in sola lettura.
3. Seleziona un file o una cartella e premi Copia in.
4. Scegli dove metterlo. Un file che esiste già non viene mai sostituito senza chiedere: scegli Tieni entrambi, Sostituisci o Salta.

## Impostazioni e spazio

1. In Impostazioni, poi Anelli, accendi o spegni gli Anelli automatici e scegli quando Selvara deve avvisarti dello spazio.
2. Leggi quanti Anelli hai e quanto spazio resta.
3. Elimina un Anello e conferma. L'Anello fatto prima dell'ultimo aggiornamento non si può eliminare, e il pulsante dice perché.
4. Quando lo spazio scarseggia compare una notifica; puoi eliminare l'Anello più vecchio, alzare il limite o sospendere gli Anelli automatici.

## Cosa non contengono gli Anelli

I tuoi documenti, le foto e tutto il resto della tua cartella personale non fanno mai parte di un Anello e non vengono toccati dal tornare indietro. Per quelli usa i [Backup](backups.md).

## Se qualcosa non funziona

Se il ritorno indietro non parte, o il computer non si avvia affatto, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open {id}-rings
wait 6
screenshot rings-window
```
