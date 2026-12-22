---
title: Il telefono e il computer
category: connections
keywords: [telefono, android, notifiche, file, appunti, abbinare, rete locale, kde connect]
settings_page: kcm_{id}_privacy
related: [privacy.md, bluetooth.md, screen-sharing.md]
---

# Il telefono e il computer

Con il telefono abbinato, le sue notifiche arrivano sulla scrivania, i file viaggiano tra i due e gli appunti sono condivisi. Tutto resta dentro la tua rete.

## Abbinare il telefono

1. Assicurati che il telefono e il computer siano sulla stessa rete Wi-Fi.
2. Apri Impostazioni, poi Telefono.
3. Sul telefono installa l'app che la finestra nomina, aprila e permettile di trovare dispositivi sulla rete.
4. Il telefono compare sul computer con il suo nome; premi Abbina.
5. Un codice appare su entrambi; confermalo su entrambi. Ora i due sono abbinati.

## Cosa ottieni

1. Accendi Notifiche per vedere i messaggi del telefono sulla scrivania; compaiono come qualsiasi altra notifica, e un clic apre l'app del telefono che l'ha mandata.
2. Invia un file: premi Invia file, scegli il file e indica il telefono. Sul telefono compare una richiesta di accettare.
3. Ricevi un file: premi Invia file sul telefono e accettalo qui; finisce in Download.
4. Accendi Appunti condivisi per copiare su uno e incollare sull'altro.
5. La batteria del telefono e il suo segnale compaiono nella stessa finestra mentre è collegato.

{{screenshot: phone-privacy-entry}}

## Tenerlo sotto controllo

1. Niente qui funziona finché non abbini: prima di allora il computer non cerca telefoni.
2. Tutto viaggia dentro la tua rete, mai attraverso internet.
3. Apri Impostazioni, poi Privacy per leggere che il collegamento al telefono è elencato lì e per spegnerlo del tutto.
4. Premi Separa su un telefono che non usi più; il collegamento finisce subito.
5. L'abbinamento funziona solo con telefoni sulla stessa rete; se il telefono è sui dati mobili, non comparirà.

## Da sapere

1. Un telefono abbinato compare nella lista ogni volta che è sulla stessa rete, senza niente da fare.
2. Una notifica che chiudi sul computer resta sul telefono, e viceversa.
3. Se cambi spesso rete, abbina di nuovo dopo il cambio: il collegamento segue la rete su cui sei.

## Se qualcosa non funziona

Se il telefono non compare, o le notifiche smettono di arrivare, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The phone page has no id yet; the Privacy page holds the entry that turns
# the phone link off, and is the stable page for this guide.
open kcm_{id}_privacy
wait 5
screenshot phone-privacy-entry
```
