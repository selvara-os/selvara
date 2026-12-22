---
title: Backup dei tuoi file
category: system
keywords: [backup, salvare, ripristinare, disco esterno, cifrato, disco di rete, copia]
settings_page: "{id}-backup"
related: [storage.md, rings.md, migrating.md]
---

# Backup dei tuoi file

Un backup è una copia dei tuoi documenti, delle foto e delle impostazioni tenuta da un'altra parte. Se il computer si perde o il suo disco si guasta, il backup riporta indietro i tuoi file.

{{screenshot: backup-app}}

## La prima volta: scegli dove

1. Collega un disco esterno, oppure collegati alla stessa rete del tuo disco di rete.
2. Apri Backup dalla griglia di tutte le app.
3. Premi Scegli un posto e indica il disco o la cartella di rete.
4. Se il posto è un disco di rete, scrivi il suo indirizzo e il tuo nome e la password per accedervi.
5. Premi Continua: l'app spiega prima cosa copierà, cioè la tua cartella personale, e chiede una password per proteggere il backup.

## Accenderlo

1. Accendi i backup automatici.
2. Scegli ogni quanto: ogni ora, ogni giorno o ogni settimana.
3. Lascia il disco collegato, oppure collegalo quando l'app te lo ricorda.
4. Il primo backup copia tutto e richiede un po' di tempo; quelli dopo copiano solo ciò che è cambiato e sono veloci.

## Recuperare un file

1. Apri Backup e scegli Sfoglia.
2. Scegli una data: la lista ha una voce per ogni volta che un backup è stato fatto.
3. Muoviti tra le cartelle come nell'app File e seleziona il file o la cartella che hai perso.
4. Premi Ripristina e scegli se rimetterlo dov'era o in un altro posto.
5. Un file che esiste già non viene mai sostituito senza chiedere: scegli Tieni entrambi, Sostituisci o Salta.
6. Ripristinare un file non cambia mai nient'altro sul computer.

## Tenerlo al sicuro

1. Scrivi la password del backup in un posto sicuro: senza di essa il backup non si legge, né da te né da altri.
2. Tieni il disco lontano dal computer quando non fai il backup, così un furto o un incidente ti costano solo la copia.
3. Controlla il backup ogni tanto: apri Sfoglia, scegli la data più recente e guarda i file di oggi.
4. Un backup non è un Anello: gli Anelli tengono il sistema prima di un cambiamento e mai i tuoi documenti; vedi [Anelli: tornare indietro nel tempo](rings.md).

## Se qualcosa non funziona

Se il backup si ferma, o il disco non viene visto, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# A disk has to be attached in the guest before the app shows a place to
# choose; the first window is captured here.
open {id}-backup
wait 5
screenshot backup-app
```
