---
title: Profili di alimentazione e batteria
category: system
keywords: [alimentazione, batteria, risparmio energetico, prestazioni, bilanciato, limite di carica, salute]
settings_page: kcm_powerdevilprofilesconfig
related: [appearance.md, control-center.md, external-displays.md]
---

# Profili di alimentazione e batteria

Un'impostazione decide quanto il computer si trattiene per risparmiare energia e quanto si concede per la velocità. La scegli tu; Selvara non la cambia mai alle tue spalle.

{{screenshot: power-profiles}}

## Scegliere un profilo

1. Apri Impostazioni, poi Alimentazione, oppure usa la voce del Control Center.
2. Scegline uno:
   - **Risparmio energetico**: lo schermo si abbassa prima, il processore si trattiene, le animazioni si accorciano e il vetro si spegne, perché l'hai chiesto tu.
   - **Bilanciato**: il predefinito. Tutta la velocità quando serve, tranquillo quando non serve.
   - **Prestazioni**: processore, scheda grafica e frequenza dello schermo al massimo. Consuma più batteria; a batteria la pagina lo dice.
3. Chiudi la finestra: il cambio vale subito, senza riavviare.
4. Il profilo scelto resta dopo un riavvio. Niente lo cambia da solo quando la batteria è bassa; ricevi invece una notifica.

## Leggere la batteria

1. Clicca il simbolo della batteria nella barra in alto per vedere quanta carica resta e quanto durerà al ritmo attuale.
2. Apri Impostazioni, poi Batteria, per leggere Salute della batteria: quanta capacità originale tiene ancora.
3. Leggi la lista di cosa ha usato più energia oggi, con la quota di ogni app.
4. Accendi il limite di carica se tieni il computer sempre collegato; la batteria si ferma al livello che scegli e dura più a lungo.

{{screenshot: battery-page}}

## Piccole cose che aiutano

1. Abbassa la luminosità dal Control Center; di solito è lo schermo a consumare di più.
2. Chiudi le app che non usi, o lascia che la scrivania ti mostri quali sono pesanti in Impostazioni, poi Batteria.
3. Spegni Bluetooth e Wi-Fi quando non li usi.
4. Usa Risparmio energetico in aereo o a lezione, e Prestazioni solo mentre giochi o lavori su immagini e video.

## Se qualcosa non funziona

Se il computer diventa lento senza motivo, o la batteria si scarica molto in fretta, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_powerdevilprofilesconfig
wait 4
screenshot power-profiles
open kcm_{id}_battery
expect "Battery health"
screenshot battery-page
```
