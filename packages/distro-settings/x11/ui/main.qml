// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCMUtils
import org.@DISTRO_ID@.design

// Settings > About > Compatibility Mode (ADR-0244). The names of the two
// display systems are proper names, passed into the sentences unchanged.
KCMUtils.SimpleKCM {
    id: root

    readonly property string domain: "kcm_@DISTRO_ID@_x11"
    readonly property string x11Name: "X11"
    readonly property string waylandName: "Wayland"

    // A paragraph inside a group.
    component Paragraph: QQC2.Label {
        Layout.fillWidth: true
        Layout.leftMargin: 14
        Layout.rightMargin: 14
        Layout.topMargin: 8
        Layout.bottomMargin: 8
        wrapMode: Text.WordWrap
    }

    SettingsColumn {
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: true
            type: kcm.x11 ? Kirigami.MessageType.Information : Kirigami.MessageType.Positive
            text: kcm.x11
                  ? i18ndc(root.domain, "@info %1 is the name of the older display system", "This computer uses the compatibility mode (%1).", root.x11Name)
                  : i18ndc(root.domain, "@info %1 is the name of the modern display system", "This computer uses the modern display system (%1). Nothing is limited.", root.waylandName)
        }

        // 1. The reason.
        SettingsGroup {
            visible: kcm.x11
            title: i18ndc(root.domain, "@title:group", "Reason")
            Paragraph {
                text: kcm.reason === "driver"
                      ? (kcm.graphicsCard.length > 0
                         ? i18ndc(root.domain, "@info %1 is the name of a graphics card", "The graphics card (%1) is not supported by the modern display system.", kcm.graphicsCard)
                         : i18ndc(root.domain, "@info", "The graphics card is not supported by the modern display system."))
                      : i18ndc(root.domain, "@info", "Chosen at login.")
            }
        }

        // 2. What the two are.
        SettingsGroup {
            title: i18ndc(root.domain, "@title:group", "Two ways to draw the screen")
            Paragraph {
                text: i18ndc(root.domain, "@info %1 is the name of the modern display system", "%1 is the modern way the system draws windows on the screen: safer and smoother.", root.waylandName)
            }
            Paragraph {
                text: i18ndc(root.domain, "@info %1 is the name of the older display system", "%1 is the older way, kept for computers whose graphics cannot use the modern one.", root.x11Name)
            }
        }

        // 3. Why this computer uses it.
        SettingsGroup {
            visible: kcm.x11
            title: i18ndc(root.domain, "@title:group", "Why this computer uses it")
            Paragraph {
                text: kcm.reason === "driver"
                      ? i18ndc(root.domain, "@info", "The driver this graphics card needs works only with the older display system. @DISTRO_NAME@ starts in compatibility mode so the card runs at full speed.")
                      : i18ndc(root.domain, "@info", "The system switched to the compatibility mode by itself because the modern mode could not start properly on this computer. It switches back by itself as soon as the graphics driver changes, for example after an update.")
            }
        }

        // 4. What is different.
        SettingsGroup {
            visible: kcm.x11
            title: i18ndc(root.domain, "@title:group", "What is different")
            Paragraph {
                text: "• " + i18ndc(root.domain, "@info", "Apps can see what you type in other apps, and can capture the screen without asking.")
            }
            Paragraph {
                text: "• " + i18ndc(root.domain, "@info", "Touchpad gestures are limited.")
            }
            Paragraph {
                text: "• " + i18ndc(root.domain, "@info", "Each display cannot have its own size for text and windows.")
            }
            Paragraph {
                text: "• " + i18ndc(root.domain, "@info", "Touchscreens, HDR and variable refresh rate are limited or missing.")
            }
        }

        // 5. Beta.
        SettingsGroup {
            visible: kcm.x11
            title: i18ndc(root.domain, "@title:group", "In beta")
            Paragraph {
                text: i18ndc(root.domain, "@info", "The compatibility mode is in beta: some parts of @DISTRO_NAME@ may look or work differently in it.")
            }
        }

        // 6. Going back.
        SettingsGroup {
            visible: kcm.x11
            title: i18ndc(root.domain, "@title:group", "Going back to the modern mode")
            Paragraph {
                text: i18ndc(root.domain, "@info", "Restart the computer. The modern mode starts again by itself as soon as the graphics driver changes, for example after an update.")
            }
            Paragraph {
                visible: kcm.reason === "driver"
                text: i18ndc(root.domain, "@info", "The modern mode needs a newer graphics card or driver, so on this computer switching may not work.")
            }
        }
    }
}
