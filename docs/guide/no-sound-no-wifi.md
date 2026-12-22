---
title: No sound or no Wi-Fi
category: troubleshooting
keywords: [no sound, silent, audio, no wi-fi, wireless, network, not found, mute]
settings_page: kcm_pulseaudio
related: [wifi.md, bluetooth.md, troubleshooting.md]
---

# No sound or no Wi-Fi

Two problems that look serious and are usually one switch away. Take them in order.

## No sound

1. Click the speaker in the top bar and check the volume: it must not be at zero, and the speaker symbol must not show a line through it.
2. Look at the entry above the slider: it names the output in use. Choose the one you want, such as the speakers or the headphones.
3. If your headphones are Bluetooth, click the Bluetooth symbol and check that they are connected.
4. Play something and click an app's icon in the Dock with the middle button: a line through it means that app is muted on its own.
5. Open Settings, then Sound, and check that the right output is chosen there too, and that the volume of each app is not at zero.
6. Restart the app that has no sound; some apps choose their output only when they start.

{{screenshot: sound-settings}}

## No Wi-Fi

1. Click the Wi-Fi symbol in the top bar: turn Wi-Fi on if it is off, and turn Airplane mode off in the Control Center.
2. Read the list: if your network is there, click it and type the password again.
3. If the list is empty, move closer to the router and wait a few seconds.
4. Turn the computer's Wi-Fi off and on again: that is often enough.
5. If your network does not appear, choose Other Network and type its name exactly; see [Join a Wi-Fi network](wifi.md).
6. Turn the router off for thirty seconds and on again, then wait for it to come back.

{{screenshot: no-wifi-settings}}

## When it still does not work

1. Try another device on the same network: if it also fails, the problem is the network, not the computer.
2. Open Settings, then Privacy, and check that Network Guard is not blocking the app you are using.
3. A page that will not load may be a website problem rather than a connection problem: try another site.
4. If the sound is silent in one app only, the app's own audio settings may be set to a device that is not connected.

## If something goes wrong

If both are still dead, or the computer behaves strangely in other ways, see [When something goes wrong](troubleshooting.md).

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
