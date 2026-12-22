---
title: Spazio e dischi
category: system
keywords: [spazio, disco, usb, formattare, espellere, pulizia, cestino, spazio delle app]
settings_page: kcm_{id}_storage
related: [backups.md, rings.md, install-app-file.md]
---

# Spazio e dischi

Una pagina mostra cosa riempie ogni disco, cosa puoi togliere e cosa puoi fare con un disco che colleghi.

{{screenshot: storage-page}}

## Vedere cosa riempie un disco

1. Apri Impostazioni, poi Archiviazione.
2. Leggi la barra di ogni disco: App, Documenti, Immagini, Video, Musica, Sistema, Anelli e Altro, poi lo spazio libero.
3. Clicca un disco per leggere i dettagli: nome, modello, dimensione, file system, salute e se è collegato.
4. Clicca App per vedere ogni app installata con lo spazio che occupa, dati compresi; ordina per dimensione per trovare quelle pesanti, e premi Disinstalla o Svuota cache lì.
5. Il disco con il sistema sopra è in sola lettura su questa pagina, sempre: niente qui può danneggiare il computer.

## Liberare spazio

1. Scorri fino alla sezione della pulizia.
2. Scegli cosa svuotare: il Cestino, le cache delle app installate, i componenti che nessuna app usa più, o i vecchi Anelli.
3. Leggi cosa verrà rimosso e quanto spazio libera prima di confermare. Niente viene rimosso finché non premi il pulsante.
4. Per gli Anelli, il pulsante apre Anelli; vedi [Anelli: tornare indietro nel tempo](rings.md).

## Lavorare con un disco collegato

1. Collega una chiavetta USB o un disco esterno; compare in File e su questa pagina.
2. Rinominalo: scrivi il nuovo nome e conferma.
3. Premi Espelli prima di scollegarlo, così niente resta scritto a metà.
4. Formattalo per partire da vuoto: scegli exFAT per usarlo anche su Windows e macOS, ext4 o Btrfs per usarlo solo qui, FAT32 per chiavette piccole e dispositivi vecchi, NTFS per tenere i file di Windows come sono.
5. Crea, elimina o ridimensiona le partizioni su un disco che non è quello del sistema.
6. Ogni azione che cancella dati chiede prima, nominando il modello del disco e la sua dimensione, e dice chiaramente che i dati non ci saranno più.

## Se qualcosa non funziona

Se un disco non compare, o mostra zero spazio, vedi [Quando qualcosa non funziona](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_storage
wait 5
screenshot storage-page
```
