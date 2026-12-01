/*
    Windows 11's Task View button (KDE layer; a panel gets it from the widget list, or from a
    layout, as dotfiles-plasma's): an icon of virtual desktops, sized and highlighted like the
    task manager's pinned apps. The pointer resting on it opens the desktops in a row, each with
    the icons of its windows, and on the right a card that adds one: a click switches to a
    desktop, its cross removes it. A click on the button opens KWin's Overview, Plasma's own
    desktop switcher (its bar of desktops over the windows).

    The desktops are read through libtaskmanager (VirtualDesktopInfo, TasksModel) and changed
    through KWin's D-Bus interface: VirtualDesktopInfo has no methods in QML (bootc/AGENTS.md).

    SPDX-License-Identifier: MIT
*/
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami
import org.kde.ksvg as KSvg
import org.kde.taskmanager as TaskManager
import org.kde.plasma.workspace.dbus as DBus

PlasmoidItem {
    id: root

    readonly property var desktopIds: desktopInfo.desktopIds
    readonly property int currentIndex: desktopIds.indexOf(desktopInfo.currentDesktop)
    readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical

    // Over the button or over the open popup: hovering opens the popup, leaving both closes it
    property bool buttonHovered: false
    readonly property bool popupHovered: (root.fullRepresentationItem as Desktops)?.hovered ?? false

    // System Settings' own icon of the virtual desktops: a grid with the current one lit, in
    // colour like the pinned apps (Breeze draws it at 32 px)
    Plasmoid.icon: "preferences-desktop-virtual"
    // As the task manager: the panel leaves no margins around it, so the button is as thick as a
    // task and its icon as big as a pinned app's (the frame's margins are the only ones)
    Plasmoid.constraintHints: Plasmoid.CanFillArea
    preferredRepresentation: compactRepresentation
    // No tooltip: the popup is what the pointer brings up
    toolTipMainText: ""
    toolTipSubText: ""

    function tint(color: color, alpha: real): color {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function call(message: var): void {
        DBus.SessionBus.asyncCall(message, () => {}, error => console.warn("Task View:", message.member, error.error.message));
    }

    function desktopManager(member: string, signature: string, args: var): void {
        call({
            "service": "org.kde.KWin",
            "path": "/VirtualDesktopManager",
            "iface": "org.kde.KWin.VirtualDesktopManager",
            "member": member,
            "signature": signature,
            "arguments": args,
        });
    }

    function switchTo(id: var): void {
        call({
            "service": "org.kde.KWin",
            "path": "/VirtualDesktopManager",
            "iface": "org.freedesktop.DBus.Properties",
            "member": "Set",
            "signature": "(ssv)",
            "arguments": ["org.kde.KWin.VirtualDesktopManager", "current", new DBus.variant(String(id))],
        });
    }

    function addDesktop(): void {
        // At the end, named by KWin ("Escriptori N")
        desktopManager("createDesktop", "(us)", [new DBus.uint32(desktopIds.length), ""]);
    }

    function removeDesktop(id: var): void {
        // KWin moves its windows to a neighbour
        desktopManager("removeDesktop", "(s)", [String(id)]);
    }

    function openOverview(): void {
        call({
            "service": "org.kde.kglobalaccel",
            "path": "/component/kwin",
            "iface": "org.kde.kglobalaccel.Component",
            "member": "invokeShortcut",
            "signature": "(s)",
            "arguments": ["Overview"],
        });
    }

    function updateHover(): void {
        if (buttonHovered || popupHovered) {
            closeTimer.stop();
            if (buttonHovered && !expanded) {
                openTimer.restart();
            }
        } else {
            openTimer.stop();
            if (expanded) {
                closeTimer.restart();
            }
        }
    }

    onButtonHoveredChanged: updateHover()
    onPopupHoveredChanged: updateHover()
    onExpandedChanged: () => {
        if (!root.expanded) {
            openTimer.stop();
            closeTimer.stop();
        }
    }

    Timer {
        id: openTimer
        interval: 300
        onTriggered: root.expanded = true
    }

    // Long enough to cross the gap between the button and the popup
    Timer {
        id: closeTimer
        interval: 400
        onTriggered: root.expanded = false
    }

    TaskManager.VirtualDesktopInfo {
        id: desktopInfo
    }

    TaskManager.ActivityInfo {
        id: activityInfo
    }

    compactRepresentation: MouseArea {
        id: button

        readonly property bool highlighted: containsMouse || root.expanded
        readonly property string edge: ["north", "east", "south", "west"][[PlasmaCore.Types.TopEdge,
            PlasmaCore.Types.RightEdge, PlasmaCore.Types.BottomEdge, PlasmaCore.Types.LeftEdge].indexOf(Plasmoid.location)] ?? "south"

        // A pinned app's size in the task manager: as long as the panel is thick, plus the task
        // frame's margins (LayoutMetrics.preferredMaxWidth, icons only)
        Layout.minimumWidth: root.vertical ? 0 : height + taskFrame.margins.left + taskFrame.margins.right
        Layout.maximumWidth: Layout.minimumWidth
        Layout.minimumHeight: root.vertical ? width + taskFrame.margins.top + taskFrame.margins.bottom : 0
        Layout.maximumHeight: root.vertical ? Layout.minimumHeight : Infinity

        hoverEnabled: true
        onContainsMouseChanged: root.buttonHovered = containsMouse
        onClicked: {
            root.expanded = false;
            root.openOverview();
        }

        Accessible.name: "Visualització de tasques"
        Accessible.description: "Escriptori " + (root.currentIndex + 1)
        Accessible.role: Accessible.Button

        // The task manager's frames (main.qml, Task.qml, TaskTools.js): the margins of the normal
        // one place the icon as a pinned app's, a launcher's hover one highlights it the same way
        KSvg.FrameSvgItem {
            id: taskFrame
            visible: false
            imagePath: "widgets/tasks"
            prefix: [button.edge + "-normal", "normal"]
        }

        KSvg.FrameSvgItem {
            anchors.fill: parent
            imagePath: "widgets/tasks"
            prefix: [button.edge + "-launcher-hover", "launcher-hover", button.edge + "-hover", "hover"]
            opacity: button.highlighted ? 1 : 0
        }

        Kirigami.Icon {
            anchors {
                fill: parent
                leftMargin: taskFrame.margins.left
                topMargin: taskFrame.margins.top
                rightMargin: taskFrame.margins.right
                bottomMargin: taskFrame.margins.bottom
            }
            source: Plasmoid.icon
            active: button.highlighted
        }
    }

    fullRepresentation: Desktops {}

    component Desktops: Item {
        id: desktops

        readonly property bool hovered: hoverHandler.hovered
        // One row, the new desktop's card on the right: the cards narrow down to fit the screen
        readonly property int cards: root.desktopIds.length + 1
        readonly property int cardWidth: Math.max(Kirigami.Units.gridUnit * 4, Math.min(Kirigami.Units.gridUnit * 8,
            Math.floor((Screen.width * 0.9 - (cards + 1) * Kirigami.Units.largeSpacing) / cards)))

        Layout.minimumWidth: row.implicitWidth + Kirigami.Units.largeSpacing * 2
        Layout.minimumHeight: row.implicitHeight + Kirigami.Units.largeSpacing * 2
        Layout.maximumWidth: Layout.minimumWidth
        Layout.maximumHeight: Layout.minimumHeight

        HoverHandler {
            id: hoverHandler
        }

        RowLayout {
            id: row

            anchors.centerIn: parent
            spacing: Kirigami.Units.largeSpacing

            Repeater {
                model: root.desktopIds

                delegate: Card {
                    id: card

                    required property var modelData
                    required property int index

                    readonly property bool current: card.index === root.currentIndex
                    // The app icons that fit across the card
                    readonly property int fits: Math.max(1, Math.floor((card.cardWidth - Kirigami.Units.smallSpacing * 2)
                        / (Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing)) - 1)

                    cardWidth: desktops.cardWidth
                    name: desktopInfo.desktopNames[card.index] ?? ""
                    highlighted: card.current
                    onClicked: {
                        if (!card.current) {
                            root.switchTo(card.modelData);
                        }
                        root.expanded = false;
                    }

                    TaskManager.TasksModel {
                        id: windows

                        filterByVirtualDesktop: true
                        virtualDesktop: card.modelData
                        filterByActivity: true
                        activity: activityInfo.currentActivity
                        filterByScreen: false
                        filterMinimized: false
                        groupMode: TaskManager.TasksModel.GroupApplications
                        groupInline: false
                    }

                    // The apps of its windows, as the pager's icons
                    Row {
                        anchors.centerIn: parent
                        spacing: Kirigami.Units.smallSpacing
                        visible: windows.count > 0

                        Repeater {
                            model: windows

                            delegate: Kirigami.Icon {
                                required property var decoration
                                required property int index

                                visible: index < card.fits
                                width: Kirigami.Units.iconSizes.medium
                                height: width
                                source: decoration
                            }
                        }

                        PlasmaComponents3.Label {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: windows.count > card.fits
                            text: "+" + (windows.count - card.fits)
                            opacity: 0.7
                        }
                    }

                    PlasmaComponents3.Label {
                        anchors.centerIn: parent
                        visible: windows.count === 0
                        text: "Cap finestra"
                        opacity: 0.6
                    }

                    PlasmaComponents3.ToolButton {
                        anchors {
                            top: parent.top
                            right: parent.right
                            margins: Kirigami.Units.smallSpacing
                        }
                        visible: card.hovered && root.desktopIds.length > 1
                        icon.name: "window-close-symbolic"
                        display: PlasmaComponents3.AbstractButton.IconOnly
                        text: "Tanca l'escriptori"
                        onClicked: root.removeDesktop(card.modelData)

                        PlasmaComponents3.ToolTip.text: text
                        PlasmaComponents3.ToolTip.visible: hovered
                        PlasmaComponents3.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                }
            }

            Card {
                cardWidth: desktops.cardWidth
                name: "Nou escriptori"
                onClicked: root.addDesktop()

                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: Kirigami.Units.iconSizes.medium
                    height: width
                    source: "list-add-symbolic"
                }
            }
        }
    }

    // A desktop's miniature with its name below; its children go on the miniature
    component Card: ColumnLayout {
        id: cardItem

        property int cardWidth
        property string name
        property bool highlighted: false
        readonly property bool hovered: cardHover.hovered
        default property alias content: area.data

        signal clicked()

        spacing: Kirigami.Units.smallSpacing

        Rectangle {
            Layout.preferredWidth: cardItem.cardWidth
            Layout.preferredHeight: Math.round(cardItem.cardWidth * 0.625)
            radius: Kirigami.Units.cornerRadius
            color: root.tint(Kirigami.Theme.textColor, cardItem.hovered ? 0.14 : 0.06)
            border.width: cardItem.highlighted ? 2 : 1
            border.color: cardItem.highlighted ? Kirigami.Theme.highlightColor : root.tint(Kirigami.Theme.textColor, 0.2)

            HoverHandler {
                id: cardHover
            }

            // The buttons on it are its children: a click on them stays theirs
            MouseArea {
                id: area
                anchors.fill: parent
                onClicked: cardItem.clicked()
            }
        }

        PlasmaComponents3.Label {
            Layout.preferredWidth: cardItem.cardWidth
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: cardItem.name
            font.weight: cardItem.highlighted ? Font.DemiBold : Font.Normal
        }
    }
}
