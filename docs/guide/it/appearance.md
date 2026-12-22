---
title: Chiaro, scuro, vetro e animazioni
category: personalisation
keywords: [aspetto, chiaro, scuro, colore principale, vetro, sfocatura, trasparenza, animazioni]
settings_page: kcm_{id}_appearance
related: [shortcut-schemes.md, widgets.md, power-profiles.md]
---

# Chiaro, scuro, vetro e animazioni

L'aspetto di Selvara è fatto di poche impostazioni che valgono per tutte le app insieme, senza riavviare.

{{screenshot: appearance-page}}

## Chiaro o scuro

1. Apri Impostazioni, poi Aspetto.
2. Scegli Chiaro o Scuro sotto "Chiaro o scuro", oppure clicca la voce chiaro e scuro nel Control Center.
3. Ogni finestra, menu e pannello cambia subito, comprese le app già aperte.
4. Scegli Automatico se vuoi che il sistema segua l'ora del giorno.

## Il tuo colore

1. Scegli un colore principale nella stessa pagina: colora pulsanti, cursori, la voce selezionata e i puntini del Dock.
2. Guarda l'anello di selezione intorno al colore: resta visibile su ogni colore, sia chiaro sia scuro.

## Il vetro

1. Leggi la sezione Vetro: controlla quanto si vede lo sfondo attraverso i pannelli, il Dock e i menu.
2. Muovi il cursore della tinta per passare da trasparente a colorato: trasparente è più leggero, colorato tiene il testo più leggibile su uno sfondo pieno di dettagli.
3. Accendi Riduci trasparenza se preferisci superfici piene; il testo diventa ancora più leggibile e il computer ha meno lavoro da fare.
4. Il vetro non dipende da quanto è veloce il computer: è acceso perché lo vuoi tu, e resta come lo imposti.

## Le animazioni

1. Trova l'impostazione delle animazioni nella stessa pagina.
2. **Complete** è il valore predefinito su ogni computer: tutto il movimento, il rimbalzo del Dock, l'apertura e la chiusura delle finestre.
3. **Ridotte** accorcia le animazioni e toglie il rimbalzo, per una scrivania più calma.
4. **Minime** spegne le animazioni.
5. Selvara non abbassa mai questo valore da solo, nemmeno su un computer vecchio; l'unica eccezione è Risparmio energetico, che scegli tu. Vedi [Profili di alimentazione e batteria](power-profiles.md).

## Il resto dell'aspetto

1. Apri Impostazioni, poi Sfondo, per scegliere una foto o una cartella di foto che cambiano da sole.
2. Apri Impostazioni, poi Stile del puntatore, per scegliere il puntatore.
3. Apri Impostazioni, poi Barra in alto, per decidere cosa mostra la barra.

## Se qualcosa non funziona

Se il testo è difficile da leggere, o la scrivania scatta, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_appearance
expect "Light or dark"
screenshot appearance-page
```
