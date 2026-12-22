---
title: Niente audio o niente Wi-Fi
category: troubleshooting
keywords: [niente audio, silenzio, suono, niente wi-fi, wireless, rete, non trovata, muto]
settings_page: kcm_pulseaudio
related: [wifi.md, bluetooth.md, troubleshooting.md]
---

# Niente audio o niente Wi-Fi

Due problemi che sembrano gravi e di solito stanno a un interruttore di distanza. Affrontali in ordine.

## Niente audio

1. Clicca l'altoparlante nella barra in alto e controlla il volume: non deve essere a zero, e il simbolo non deve avere una barra sopra.
2. Guarda la voce sopra il cursore: nomina l'uscita in uso. Scegli quella che vuoi, per esempio gli altoparlanti o le cuffie.
3. Se le cuffie sono Bluetooth, clicca il simbolo del Bluetooth e controlla che siano collegate.
4. Riproduci qualcosa e clicca l'icona di un'app nel Dock con il tasto centrale: una barra sopra significa che quell'app è silenziata per conto suo.
5. Apri Impostazioni, poi Suono, e controlla che anche lì sia scelta l'uscita giusta, e che il volume di ogni app non sia a zero.
6. Riavvia l'app che non ha suono; alcune app scelgono l'uscita solo quando partono.

{{screenshot: sound-settings}}

## Niente Wi-Fi

1. Clicca il simbolo del Wi-Fi nella barra in alto: accendi il Wi-Fi se è spento, e spegni la modalità aereo nel Control Center.
2. Leggi la lista: se la tua rete c'è, cliccala e scrivi di nuovo la password.
3. Se la lista è vuota, avvicinati al router e aspetta qualche secondo.
4. Spegni e riaccendi il Wi-Fi del computer: spesso basta.
5. Se la tua rete non compare, scegli Altra rete e scrivi il suo nome esatto; vedi [Collegarsi a una rete Wi-Fi](wifi.md).
6. Spegni il router per trenta secondi e riaccendilo, poi aspetta che torni.

{{screenshot: no-wifi-settings}}

## Quando ancora non funziona

1. Prova un altro dispositivo sulla stessa rete: se fallisce anche lui, il problema è la rete, non il computer.
2. Apri Impostazioni, poi Privacy, e controlla che Guardia di rete non stia bloccando l'app che usi.
3. Una pagina che non si carica può essere un problema del sito più che della connessione: prova un altro sito.
4. Se il silenzio è in una sola app, le sue impostazioni audio possono puntare a un dispositivo non collegato.

## Se qualcosa non funziona

Se entrambi sono ancora fermi, o il computer si comporta in modo strano anche in altro, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_pulseaudio
wait 6
screenshot sound-settings
open kcm_networkmanagement
wait 6
screenshot no-wifi-settings
```
