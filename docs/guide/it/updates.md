---
title: I tre tipi di aggiornamento
category: system
keywords: [aggiornamenti, aggiornamento di sicurezza, correzione rapida, versione, riavvio, stanotte]
settings_page: kcm_{id}_updates
related: [rings.md, failed-update.md, whats-new-nightly-3.md]
---

# I tre tipi di aggiornamento

Selvara presenta gli aggiornamenti come versioni, così come fa un'app, e non come un mucchio di parti dai nomi illeggibili. Sono di tre tipi, e decidi tu quando fare ognuno.

{{screenshot: updates-page}}

## Vedere cosa c'è

1. Apri Impostazioni, poi Aggiornamento software.
2. Premi Cerca ora. Selvara controlla una volta al giorno da solo se lasci attivo "Controlla gli aggiornamenti una volta al giorno"; finché non premi qualcosa non viene scaricato niente, tranne le correzioni di sicurezza che si installano da sole finché è attivo "Installa automaticamente gli aggiornamenti di sicurezza".
3. Leggi la lista. Ogni voce dice di che tipo è:
   - **Aggiornamento Selvara**: una nuova versione, con il suo nome, per esempio Nightly 3, poche righe su cosa cambia, lo spazio e un pulsante.
   - **Correzione rapida Selvara**: una piccola riparazione urgente di Selvara stesso. Si installa subito.
   - **Aggiornamento di sicurezza**: una voce sola che porta le correzioni di sicurezza del giorno. Si installa subito.
4. Apri Mostra dettagli su una voce per leggere la lista di cosa cambia. Copia dettagli mette quella lista negli appunti se ti serve chiedere aiuto.

## Installarne uno

1. Premi il pulsante sulla voce che vuoi, per esempio Aggiorna ora.
2. Se la voce cambia qualcosa del sistema, Selvara prima salva un Anello del computer com'è adesso; vedi [Anelli: tornare indietro nel tempo](rings.md).
3. Guarda l'avanzamento nella stessa finestra. Niente si chiude finché non è finito, e un errore resta sullo schermo con cosa fare.
4. Riavvia quando Selvara lo chiede. Niente si riavvia mentre stai lavorando.
5. Scegli Aggiorna stanotte per farlo più tardi; l'Island mostra allora un discreto "Aggiornamenti stanotte" con Annulla e Aggiorna ora.

## Dopo un aggiornamento

1. Apri Impostazioni, poi Informazioni, per leggere il nome esatto della versione che stai usando.
2. Leggi Novità dall'app Benvenuto per vedere cosa è cambiato per te.
3. Cerca nello Store gli aggiornamenti delle app: le app si aggiornano lì, non qui, e l'icona dello Store nel Dock porta un badge mentre qualcosa aspetta.

## Se qualcosa non funziona

Se un aggiornamento si ferma a metà, o il computer dopo non parte normalmente, vedi [Un aggiornamento non portato a termine](failed-update.md). Per tutto il resto, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_updates
expect "Check for updates once a day"
screenshot updates-page
```
