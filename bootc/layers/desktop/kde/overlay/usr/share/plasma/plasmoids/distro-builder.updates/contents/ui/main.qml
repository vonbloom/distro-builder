/*
    The tray indicator of the bootc updates (KDE layer): hidden while there is nothing to do. With
    the image bootc-update staged, a reboot icon whose popup reboots (Plasma's own prompt) or looks
    for a newer image; with an image that did not boot, a warning. The state comes from
    bootc-update-status, run every few minutes and whenever the popup opens.

    SPDX-License-Identifier: MIT
*/
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.plasma.workspace.dbus as DBus

PlasmoidItem {
    id: root

    readonly property string statusCommand: "bootc-update-status"
    // As the timer runs it: polkit asks for the password of a wheel user (Plasma's agent)
    readonly property string checkCommand: "systemctl start bootc-update.service"

    // staged, failed or none (bootc-update-status)
    property string updateState: "none"
    property string summary: ""
    property string body: ""
    property bool checking: false
    property bool checkFailed: false

    Plasmoid.status: updateState === "none" ? PlasmaCore.Types.HiddenStatus : PlasmaCore.Types.ActiveStatus
    // Breeze's reboot arrows with a dot in the accent colour (hicolor, KDE layer)
    Plasmoid.icon: updateState === "failed" ? "dialog-warning" : "distro-builder-reboot-pending"
    toolTipMainText: summary
    toolTipSubText: body

    onExpandedChanged: () => {
        if (root.expanded) {
            root.refresh();
        }
    }

    function refresh(): void {
        executable.connectSource(statusCommand);
    }

    function check(): void {
        checking = true;
        checkFailed = false;
        executable.connectSource(checkCommand);
    }

    function reboot(): void {
        expanded = false;
        DBus.SessionBus.asyncCall({
            "service": "org.kde.LogoutPrompt",
            "path": "/LogoutPrompt",
            "iface": "org.kde.LogoutPrompt",
            "member": "promptReboot",
        }, () => {}, error => console.warn("System updates: promptReboot", error.error.message));
    }

    P5Support.DataSource {
        id: executable
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source);
            if (source === root.statusCommand) {
                const status = {};
                for (const line of data.stdout.split("\n")) {
                    const at = line.indexOf("=");
                    if (at > 0) {
                        status[line.slice(0, at)] = line.slice(at + 1);
                    }
                }
                root.updateState = status.state ?? "none";
                root.summary = status.summary ?? "";
                root.body = status.body ?? "";
            } else if (source === root.checkCommand) {
                // Also when the password prompt was dismissed
                root.checkFailed = data["exit code"] !== 0;
                root.checking = false;
                root.refresh();
            }
        }
    }

    // bootc-update runs every 4 hours: a few minutes late is soon enough
    Timer {
        interval: 5 * 60 * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    fullRepresentation: ColumnLayout {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 20
        Layout.minimumWidth: Layout.preferredWidth
        Layout.maximumWidth: Layout.preferredWidth
        Layout.minimumHeight: implicitHeight
        Layout.maximumHeight: implicitHeight
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.margins: Kirigami.Units.largeSpacing
            Layout.bottomMargin: 0
            spacing: Kirigami.Units.largeSpacing

            Kirigami.Icon {
                Layout.alignment: Qt.AlignTop
                implicitWidth: Kirigami.Units.iconSizes.large
                implicitHeight: implicitWidth
                source: root.updateState === "none" ? "update-none" : Plasmoid.icon
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                Kirigami.Heading {
                    Layout.fillWidth: true
                    level: 3
                    wrapMode: Text.Wrap
                    text: root.updateState === "none" ? "El sistema està al dia" : root.summary
                }

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    visible: text !== ""
                    text: root.body
                }

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    visible: root.checking || root.checkFailed
                    opacity: 0.7
                    text: root.checking ? "Cercant una imatge més nova…" : "No s'ha pogut comprovar."
                }
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignRight
            Layout.margins: Kirigami.Units.largeSpacing
            Layout.topMargin: 0
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents3.Button {
                text: "Comprova ara"
                icon.name: "system-software-update"
                enabled: !root.checking
                onClicked: root.check()
            }

            PlasmaComponents3.Button {
                visible: root.updateState === "staged"
                text: "Reinicia…"
                icon.name: "system-reboot"
                onClicked: root.reboot()
            }
        }
    }
}
