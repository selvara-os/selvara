// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The slides shown while the system is installed, in their order. Each has
// the picture slides/<id>.jpg, taken from the real system by
// tools/slides/ (never a mock-up). French, German, Spanish and Dutch are
// machine-translated and marked for review. A slide claims only what the
// pictured release does. The list is strict JSON: tests/slides.py reads it.
.pragma library

var slides = [
    {
        "id": "taskbar",
        "title": {
            "en": "Everything starts at the bottom",
            "it": "Tutto parte dal basso",
            "fr": "Tout part du bas",
            "de": "Alles beginnt unten",
            "es": "Todo empieza abajo",
            "nl": "Alles begint onderaan"
        },
        "line": {
            "en": "The taskbar holds your apps, your open windows and the clock. Pin the ones you use most.",
            "it": "La barra delle applicazioni tiene le app, le finestre aperte e l'orologio. Fissa quelle che usi di più.",
            "fr": "La barre des tâches réunit vos applications, vos fenêtres ouvertes et l'horloge. Épinglez vos préférées.",
            "de": "Die Taskleiste enthält Apps, offene Fenster und die Uhr. Hefte an, was du oft brauchst.",
            "es": "La barra de tareas reúne tus aplicaciones, las ventanas abiertas y el reloj. Fija las que más usas.",
            "nl": "De taakbalk bevat je apps, open vensters en de klok. Zet vast wat je het meest gebruikt."
        }
    },
    {
        "id": "launcher",
        "title": {
            "en": "All your apps, one click away",
            "it": "Tutte le tue app, a un clic",
            "fr": "Toutes vos applications, à un clic",
            "de": "Alle deine Apps, einen Klick entfernt",
            "es": "Todas tus aplicaciones, a un clic",
            "nl": "Al je apps, één klik verderop"
        },
        "line": {
            "en": "Click the logo in the corner for your apps, recent files and the power button.",
            "it": "Clicca il logo nell'angolo per le app, i file recenti e il pulsante di spegnimento.",
            "fr": "Cliquez sur le logo dans le coin pour vos applications, fichiers récents et l'arrêt.",
            "de": "Klicke auf das Logo in der Ecke für Apps, zuletzt benutzte Dateien und Ausschalten.",
            "es": "Pulsa el logotipo de la esquina para ver aplicaciones, archivos recientes y apagado.",
            "nl": "Klik op het logo in de hoek voor je apps, recente bestanden en de aan-uitknop."
        }
    },
    {
        "id": "search",
        "title": {
            "en": "Search everything",
            "it": "Cerca tutto",
            "fr": "Recherchez tout",
            "de": "Alles durchsuchen",
            "es": "Búscalo todo",
            "nl": "Zoek alles"
        },
        "line": {
            "en": "Press Super and Space to find apps, files and settings, or to do a quick sum.",
            "it": "Premi Super e Spazio per trovare app, file e impostazioni, o per fare un calcolo veloce.",
            "fr": "Appuyez sur Super et Espace pour trouver applications, fichiers et réglages, ou calculer.",
            "de": "Drücke Super und Leertaste, um Apps, Dateien und Einstellungen zu finden oder zu rechnen.",
            "es": "Pulsa Super y Espacio para encontrar aplicaciones, archivos y ajustes, o calcular.",
            "nl": "Druk op Super en Spatie om apps, bestanden en instellingen te vinden of te rekenen."
        }
    },
    {
        "id": "control-center",
        "title": {
            "en": "Control Center",
            "it": "Centro di controllo",
            "fr": "Centre de contrôle",
            "de": "Kontrollzentrum",
            "es": "Centro de control",
            "nl": "Bedieningspaneel"
        },
        "line": {
            "en": "Network, Night Light, Do Not Disturb and everyday switches in one panel.",
            "it": "Rete, luce notturna, Non disturbare e gli interruttori di ogni giorno in un solo pannello.",
            "fr": "Réseau, éclairage nocturne, Ne pas déranger et réglages du quotidien dans un seul panneau.",
            "de": "Netzwerk, Nachtlicht, Nicht stören und tägliche Schalter in einem Feld.",
            "es": "Red, luz nocturna, No molestar y los interruptores de cada día en un solo panel.",
            "nl": "Netwerk, nachtlicht, Niet storen en dagelijkse schakelaars in één paneel."
        }
    },
    {
        "id": "activity",
        "title": {
            "en": "See what is going on",
            "it": "Vedi cosa sta succedendo",
            "fr": "Voyez ce qui se passe",
            "de": "Sieh, was gerade läuft",
            "es": "Mira qué está pasando",
            "nl": "Zie wat er speelt"
        },
        "line": {
            "en": "Music, timers and downloads appear live in the taskbar.",
            "it": "Musica, timer e download compaiono in diretta nella barra delle applicazioni.",
            "fr": "Musique, minuteurs et téléchargements s'affichent en direct dans la barre des tâches.",
            "de": "Musik, Timer und Downloads erscheinen live in der Taskleiste.",
            "es": "Música, temporizadores y descargas aparecen en directo en la barra de tareas.",
            "nl": "Muziek, timers en downloads verschijnen live in de taakbalk."
        }
    },
    {
        "id": "files",
        "title": {
            "en": "Files",
            "it": "File",
            "fr": "Fichiers",
            "de": "Dateien",
            "es": "Archivos",
            "nl": "Bestanden"
        },
        "line": {
            "en": "Browse your pictures and documents. Press Space to look inside before you open.",
            "it": "Sfoglia foto e documenti. Premi Spazio per guardare dentro prima di aprire.",
            "fr": "Parcourez images et documents. Appuyez sur Espace pour jeter un œil avant d'ouvrir.",
            "de": "Durchsuche Bilder und Dokumente. Die Leertaste zeigt den Inhalt vor dem Öffnen.",
            "es": "Explora fotos y documentos. Pulsa Espacio para echar un vistazo antes de abrir.",
            "nl": "Blader door foto's en documenten. Druk op Spatie om te kijken voordat je opent."
        }
    },
    {
        "id": "preview",
        "title": {
            "en": "Preview",
            "it": "Anteprima",
            "fr": "Aperçu",
            "de": "Vorschau",
            "es": "Vista previa",
            "nl": "Voorvertoning"
        },
        "line": {
            "en": "Read PDFs and look at pictures, with room to mark them up.",
            "it": "Leggi i PDF e guarda le immagini, con gli strumenti per annotarli.",
            "fr": "Lisez des PDF et regardez des images, avec de quoi les annoter.",
            "de": "PDFs lesen und Bilder ansehen, mit Werkzeugen zum Markieren.",
            "es": "Lee archivos PDF y mira imágenes, con herramientas para anotarlos.",
            "nl": "Lees pdf's en bekijk afbeeldingen, met gereedschap om te markeren."
        }
    },
    {
        "id": "text-editor",
        "title": {
            "en": "Text Editor",
            "it": "Editor di testo",
            "fr": "Éditeur de texte",
            "de": "Texteditor",
            "es": "Editor de texto",
            "nl": "Teksteditor"
        },
        "line": {
            "en": "Notes and code in tabs, with colours that follow the kind of file.",
            "it": "Note e codice in schede, con colori adatti al tipo di file.",
            "fr": "Notes et code en onglets, avec des couleurs selon le type de fichier.",
            "de": "Notizen und Code in Tabs, farblich passend zur Dateiart.",
            "es": "Notas y código en pestañas, con colores según el tipo de archivo.",
            "nl": "Notities en code in tabbladen, met kleuren per soort bestand."
        }
    },
    {
        "id": "store",
        "title": {
            "en": "One store for every app",
            "it": "Un solo negozio per ogni app",
            "fr": "Une seule boutique pour chaque application",
            "de": "Ein Store für jede App",
            "es": "Una sola tienda para cada aplicación",
            "nl": "Eén winkel voor elke app"
        },
        "line": {
            "en": "Find, install and update apps in one place.",
            "it": "Trova, installa e aggiorna le app in un solo posto.",
            "fr": "Trouvez, installez et mettez à jour vos applications au même endroit.",
            "de": "Apps an einem Ort finden, installieren und aktualisieren.",
            "es": "Busca, instala y actualiza aplicaciones en un solo lugar.",
            "nl": "Zoek, installeer en update apps op één plek."
        }
    },
    {
        "id": "appearance",
        "title": {
            "en": "Make it look your way",
            "it": "Dagli il tuo aspetto",
            "fr": "À votre image",
            "de": "So, wie du es magst",
            "es": "A tu gusto",
            "nl": "Zoals jij het wilt"
        },
        "line": {
            "en": "Dark or light, accent colour and window buttons: change them whenever you like.",
            "it": "Scuro o chiaro, colore principale e pulsanti delle finestre: li cambi quando vuoi.",
            "fr": "Sombre ou clair, couleur d'accent et boutons des fenêtres : changez-les à tout moment.",
            "de": "Dunkel oder hell, Akzentfarbe und Fenstertasten: jederzeit änderbar.",
            "es": "Oscuro o claro, color destacado y botones de ventana: cámbialos cuando quieras.",
            "nl": "Donker of licht, accentkleur en vensterknoppen: pas ze aan wanneer je wilt."
        }
    },
    {
        "id": "gestures",
        "title": {
            "en": "Gestures",
            "it": "Gesti",
            "fr": "Gestes",
            "de": "Gesten",
            "es": "Gestos",
            "nl": "Gebaren"
        },
        "line": {
            "en": "Swipe with three or four fingers on the touchpad to switch desktops or see every window.",
            "it": "Scorri con tre o quattro dita sul touchpad per cambiare scrivania o vedere tutte le finestre.",
            "fr": "Glissez trois ou quatre doigts sur le pavé tactile pour changer de bureau ou voir toutes les fenêtres.",
            "de": "Wische mit drei oder vier Fingern über das Touchpad, um Desktops zu wechseln oder alle Fenster zu sehen.",
            "es": "Desliza tres o cuatro dedos en el panel táctil para cambiar de escritorio o ver todas las ventanas.",
            "nl": "Veeg met drie of vier vingers over het touchpad om van bureaublad te wisselen of alle vensters te zien."
        }
    },
    {
        "id": "privacy",
        "title": {
            "en": "Private by design",
            "it": "Privato per natura",
            "fr": "Privé par conception",
            "de": "Privat von Grund auf",
            "es": "Privado por diseño",
            "nl": "Privé van ontwerp"
        },
        "line": {
            "en": "No telemetry. Settings lists everything that can use the internet.",
            "it": "Nessuna telemetria. Le Impostazioni elencano tutto ciò che può usare internet.",
            "fr": "Aucune télémétrie. Les Paramètres listent tout ce qui peut utiliser Internet.",
            "de": "Keine Telemetrie. Die Einstellungen listen alles auf, was das Internet nutzen kann.",
            "es": "Sin telemetría. Ajustes muestra todo lo que puede usar internet.",
            "nl": "Geen telemetrie. Instellingen toont alles wat internet kan gebruiken."
        }
    },
    {
        "id": "updates",
        "title": {
            "en": "Updates without surprises",
            "it": "Aggiornamenti senza sorprese",
            "fr": "Des mises à jour sans surprise",
            "de": "Updates ohne Überraschungen",
            "es": "Actualizaciones sin sorpresas",
            "nl": "Updates zonder verrassingen"
        },
        "line": {
            "en": "See what is waiting and choose when to install it. Nothing restarts without you.",
            "it": "Guarda cosa c'è in attesa e scegli quando installarlo. Niente si riavvia senza di te.",
            "fr": "Voyez ce qui attend et choisissez quand l'installer. Rien ne redémarre sans vous.",
            "de": "Sieh, was ansteht, und bestimme den Zeitpunkt. Nichts startet ohne dich neu.",
            "es": "Mira qué hay pendiente y elige cuándo instalarlo. Nada se reinicia sin ti.",
            "nl": "Zie wat klaarstaat en kies wanneer. Niets herstart zonder jou."
        }
    },
    {
        "id": "welcome",
        "title": {
            "en": "Made yours in a minute",
            "it": "Tuo in un minuto",
            "fr": "À vous en une minute",
            "de": "In einer Minute deins",
            "es": "Tuyo en un minuto",
            "nl": "In een minuut van jou"
        },
        "line": {
            "en": "After the restart, Welcome helps you set things up. You can skip it.",
            "it": "Dopo il riavvio, Benvenuto ti aiuta a configurare tutto. Puoi saltarlo.",
            "fr": "Après le redémarrage, Bienvenue vous aide à tout régler. Vous pouvez passer.",
            "de": "Nach dem Neustart hilft Willkommen beim Einrichten. Du kannst es überspringen.",
            "es": "Tras reiniciar, Bienvenida te ayuda a configurarlo todo. Puedes saltarlo.",
            "nl": "Na de herstart helpt Welkom je op weg. Je kunt het overslaan."
        }
    }
]
