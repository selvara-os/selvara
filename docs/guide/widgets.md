---
title: Widgets on your desktop
category: personalisation
keywords: [widgets, clock, calendar, weather, notes, timer, calculator, system monitor]
settings_page: kcm_{id}_personalisation
related: [desktop.md, appearance.md, control-center.md]
---

# Widgets on your desktop

A widget is a small panel on the desktop that shows one thing at a glance: the time in another city, the calendar, the memory in use.

## Add one

1. Click with the right button on an empty part of the desktop.
2. Choose Edit Widgets.
3. Look through the gallery: Clock, World Clock, Calendar, Weather, Notes, Reminders, Now Playing, System Monitor, Batteries, Timer and Stopwatch, Disk Space, Photos, Calculator.
4. Drag the one you want onto the desktop, or click Add.
5. Drag it where you want it, and drag its corner to change its size.

## Set it up

1. Click a widget with the right button and choose its settings.
2. For World Clock, add the cities you care about.
3. For Calendar, choose whether to show the month, the coming events, or both.
4. For Photos, choose the folder to show; it changes the picture from time to time.
5. For System Monitor, choose what to show: processor, memory or temperature.
6. Add the same widget twice when you need two of them, for example two Notes with different texts.

## The one widget that uses the network

1. Weather is the only widget that goes online.
2. Nothing is fetched until you add it, and it asks for a city that you choose yourself: the location is never detected.
3. Open Settings, then Privacy, to read which service it uses and to turn the widget off.

{{screenshot: widgets-personalisation}}

## Remove one

1. Click the widget with the right button and choose Remove, or open Edit Widgets and click the small close button on the widget.
2. Nothing else is affected: the app or the information stays where it was.

## Good to know

1. Widgets stay where you put them and keep their size after a restart.
2. A widget that shows data from an app changes when that app changes; you never refresh it by hand.
3. If you use more than one desktop, the same widgets appear on all of them, in the same places.

## If something goes wrong

If a widget is missing, or it shows nothing, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The widget gallery opens from the desktop menu; the Personalisation page
# that holds the widget options is captured here.
open kcm_{id}_personalisation
wait 5
screenshot widgets-personalisation
```
