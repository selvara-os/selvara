---
title: Join a Wi-Fi network
category: connections
keywords: [wi-fi, wireless, network, internet, password, hidden network, airplane]
settings_page: kcm_networkmanagement
related: [control-center.md, no-sound-no-wifi.md, printers.md]
---

# Join a Wi-Fi network

Connect once and the computer remembers the network. Most home networks need only a password; schools and workplaces may use a separate sign-in method.

## Connect

1. Click the Wi-Fi symbol at the right end of the top bar, or the Wi-Fi tile in the Control Center.
2. Turn Wi-Fi on if it is off.
3. Read the list of networks around you; each shows a lock symbol if it needs a password.
4. Click the name of your network.
5. Type the password and press Connect. The symbol in the bar fills as soon as you are online.
6. From now on the computer joins this network by itself when it is in range.

## A network that does not show

1. Click the Wi-Fi symbol, then Other Network.
2. Type the exact name of the network.
3. Choose the security your network uses, type the password and press Connect.

## A network that asks for a name and a password

1. Schools and workplaces may use an enterprise network instead of one shared password. Open the network's advanced settings and choose the authentication method your organization gave you, such as PEAP, TTLS or TLS.
2. Enter credentials only in the fields named for them. For example, your organization may give you a username and password, or a client certificate instead of a password.
3. If the organization provides a certificate or server name, use those details to verify the network. Do not turn off certificate checks or accept an unexpected certificate just to make the connection work.
4. If you do not know which method or certificate to use, ask the school's or workplace's network administrator before entering your credentials.
5. If a sign-in page opens after connecting, check that it belongs to the network you intended to join before entering more information.

{{screenshot: wifi-settings}}

## Manage the networks you know

1. Open Settings, then Wi-Fi & Internet.
2. Read the details of the network you are on: its speed and its address.
3. Press Forget on a network you no longer want the computer to join by itself.
4. Move a network up the list to join it first when several are in range.
5. Turn Airplane mode on in the Control Center to disconnect everything at once, for example on a plane.

## Good to know

1. The computer remembers every network you joined and reconnects without asking.
2. A network with no lock symbol needs no password, but it is not private: anyone nearby can read it.
3. Wi-Fi and the network cable work together: when the cable is plugged in, it is the one in use.

## If something goes wrong

If no network appears, or the password is refused, see [No sound or no Wi-Fi](no-sound-no-wifi.md). If the network is fine on other devices and this computer still fails, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_networkmanagement
wait 6
screenshot wifi-settings
```
