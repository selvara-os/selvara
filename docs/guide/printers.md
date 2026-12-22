---
title: Add a printer
category: connections
keywords: [printer, print, scanner, wireless printer, usb printer, ink]
settings_page: kcm_printer_manager
related: [wifi.md, storage.md, troubleshooting.md]
---

# Add a printer

Most printers made in the last ten years work without any software to install: you add them once and press Print.

{{screenshot: printers-page}}

## Add it

1. Connect the printer to the same Wi-Fi network as the computer, or plug it in with its USB cable.
2. Open Settings, then Printers.
3. Press Add Printer.
4. Wait while the computer looks for printers around it; each one appears with its name and its model.
5. Click the one you own and press Add. The computer picks the right way to talk to it by itself.
6. Print a test page when it is offered, to be sure everything works.

## Print something

1. Open the document and press Ctrl+P, or choose Print from the app's menu.
2. Choose the printer at the top of the window.
3. Set the copies, the pages, the colour and the paper size.
4. Press Print. The printer's name appears in the top bar while a job is running, and you can cancel it there.

## Every day

1. Read the level of ink or toner in Settings, then Printers: the printer reports it.
2. Set your printer as the default so it is chosen already when you press Ctrl+P.
3. Remove a printer you no longer have; add it again whenever you need it.
4. A scanner in the same machine usually works too, from the app of your choice; the same page shows whether this printer can scan.

## Good to know

1. A printer connected by cable works even without a network; one connected by Wi-Fi needs the same network as the computer.
2. Printing works from every app that has a Print command, including the browser and the PDF viewer.
3. Two-sided printing and the paper tray are in the same window where you choose the copies.

## If something goes wrong

If the printer is not found, or a page comes out blank, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_printer_manager
wait 6
screenshot printers-page
```
