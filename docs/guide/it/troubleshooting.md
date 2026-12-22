---
title: Quando qualcosa non funziona
category: troubleshooting
keywords: [schermo nero, grafica sicura, ripristino, non parte, modalità compatibilità, aiuto]
settings_page: kcm_{id}_about
related: [failed-update.md, no-sound-no-wifi.md, rings.md]
---

# Quando qualcosa non funziona

Quasi tutti i problemi hanno una via d'uscita breve. Questa guida copre il computer che non parte normalmente o mostra uno schermo nero; gli altri due casi comuni hanno una guida loro.

## Il computer non parte o lo schermo resta nero

Questa è l'unica procedura per un computer che non parte, dopo un aggiornamento, dopo un cambio di driver o senza motivo noto. Segui i passi e fermati appena compare la scrivania.

1. Aspetta un minuto: un computer lento può essere ancora in avvio.
2. Se non compare niente, tieni premuto il pulsante di accensione finché il computer si spegne, poi riaccendilo.
3. Mentre parte, il menu di avvio compare per tre secondi: premi una freccia per fermare il conto alla rovescia.
4. Scegli **Torna a un anello** e seleziona l'Anello più recente, quello fatto subito prima che il problema iniziasse. Il computer riparte com'era allora; i tuoi documenti restano intatti, perché non fanno mai parte di un Anello. Vedi [Anelli: tornare indietro nel tempo](rings.md).
5. Se parte ma l'immagine è sbagliata o nera, riavvia e scegli invece **Grafica sicura**. Avvia il computer con l'immagine più semplice possibile e arriva sempre alla scrivania. Poi apri Impostazioni, poi Driver di sistema, e premi Torna ai driver precedenti se ne hai cambiato uno da poco.
6. Se nessuna delle due funziona, apri il menu di ripristino dal menu di avvio; è descritto più sotto.

## Il menu di avvio e cosa contiene

1. Il menu di avvio elenca il sistema da avviare, la voce **Grafica sicura** e **Torna a un anello**, che riporta il computer a un Anello salvato prima; vedi [Anelli: tornare indietro nel tempo](rings.md).
2. Offre anche un menu di ripristino, che è una schermata di testo in cui ti muovi con le frecce.
3. Nel menu di ripristino puoi tornare a un Anello, avviare con Grafica sicura, controllare e riparare i file, aprire una sessione di testo dopo aver scritto la tua password, o riavviare.

## Una parte del sistema non parte

1. Se il computer parte ma la scrivania non compare mai, molto probabilmente sei in Modalità compatibilità; la barra in alto mostra un piccolo avviso.
2. Apri Impostazioni, poi Modalità compatibilità, per leggere perché questo computer la usa e cosa significa.
3. Quella modalità disegna la scrivania nel modo classico, che funziona sulle schede grafiche vecchie. Tutto il resto si comporta allo stesso modo.

## Dove sono le altre risposte

1. Un aggiornamento fermato a metà: vedi [Un aggiornamento non portato a termine](failed-update.md).
2. Niente audio, o niente Wi-Fi: vedi [Niente audio o niente Wi-Fi](no-sound-no-wifi.md).
3. Un programma che non si apre, una stampante che non si trova, un disco che non compare: leggi prima la guida di quell'argomento; l'ultima sezione di ognuna rimanda qui.
4. Se devi chiedere aiuto, apri Impostazioni, poi Informazioni, e premi Crea rapporto hardware: raccoglie il necessario in un file solo, e niente viene inviato da nessuna parte.

{{screenshot: troubleshooting-about}}

## Se qualcosa non funziona

Se niente di questo aiuta, chiedi aiuto con il rapporto hardware descritto in "Dove sono le altre risposte" qui sopra.

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The start menu is a boot-menu entry, not a window; the About page, where
# the hardware report is made, is the page captured here.
open kcm_{id}_about
wait 5
screenshot troubleshooting-about
```
