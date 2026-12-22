---
title: Driver grafici e hardware
category: system
keywords: [driver, scheda grafica, nvidia, intel, amd, firmware, ripristino, prestazioni]
settings_page: kcm_{id}_drivers
related: [updates.md, rings.md, troubleshooting.md]
---

# Driver grafici e hardware

Un driver è la parte del sistema che parla con un pezzo di hardware. Selvara ne sceglie uno funzionante da solo, e ne propone un altro solo quando aggiunge qualcosa che ti serve.

{{screenshot: drivers-page}}

## Vedere cosa è in uso

1. Apri Impostazioni, poi Driver di sistema.
2. Leggi la riga di ogni scheda grafica: il nome della scheda e il driver in uso.
3. "Integrato nel sistema" significa che il driver è arrivato con Selvara e non richiede niente da te.
4. Leggi sotto ogni scheda se c'è un driver più recente già provato, e cosa porta.

## Installare un driver

1. Premi Installa sul driver che vuoi.
2. Leggi la finestra: cos'è il driver, perché può aiutare, quanto scarica e con quale licenza arriva.
3. Conferma, poi scrivi la tua password.
4. Selvara prima salva un Anello del sistema, così puoi tornare indietro; vedi [Anelli: tornare indietro nel tempo](rings.md).
5. Aspetta che la barra finisca, poi riavvia quando richiesto.
6. Se dopo lo schermo va peggio, apri di nuovo la pagina e premi Torna ai driver precedenti.

## Il software dei dispositivi

1. Scorri fino alla sezione del software dei dispositivi, chiamato firmware, per parti come un lettore di impronte, una docking station o una scheda di rete.
2. È spenta di default perché contatta un servizio esterno; accendila solo se vuoi quegli aggiornamenti.
3. Leggi la lista, poi premi Installa su quello che vuoi. È lo stesso percorso a un clic di sopra, con prima un Anello.

## Aggiornamenti dei driver e versioni provate

1. Gli aggiornamenti dei driver arrivano da Aggiornamento software come Correzione rapida, solo dopo che la versione è stata provata su Selvara.
2. Selvara li cerca una volta al giorno insieme agli altri aggiornamenti, e non ne installa mai uno da solo.
3. Su un portatile con due schede grafiche, la scrivania usa quella che risparmia energia e l'altra parte per i giochi e le app pesanti; scegli quale per ogni app in Impostazioni, poi Grafica.

## Se qualcosa non funziona

Se lo schermo resta nero dopo un cambio di driver, o il computer parte in Modalità compatibilità, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_drivers
expect "Driver in use"
screenshot drivers-page
```
