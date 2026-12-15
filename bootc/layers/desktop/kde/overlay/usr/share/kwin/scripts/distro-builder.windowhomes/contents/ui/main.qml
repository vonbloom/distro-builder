// Window homes (README, the KDE image): each window goes back to its monitor when the monitor
// comes back, found by serial number (KWin's connector names change at a dock), and at another dock
// to the monitor in the same place. KWin by itself restores windows only to a set of monitors they
// already were on, the same in full, within the session (its PlacementTracker). The rules are in
// homes.js; this is the KWin side.
import QtQuick
import org.kde.kwin
import "homes.js" as Homes

Item {
    id: root

    property var record: Homes.create()
    property var windows: ({}) // window key -> KWin window
    property bool sending: false // a move of ours is not the user's

    // Maker, model and serial number (KWin falls back to the EDID's numeric serial); the connector
    // when there is none. null for the placeholder KWin shows when no monitor is on
    function identity(output) {
        if (!output || output.name.startsWith("Placeholder-")) {
            return null;
        }
        if (output.serialNumber) {
            return [output.manufacturer, output.model, output.serialNumber].join("/");
        }
        return output.name;
    }

    function monitors() {
        return Array.from(Workspace.screens).filter(output => identity(output) !== null).map(output => ({
            id: identity(output),
            name: output.name,
            x: output.geometry.x,
            y: output.geometry.y,
        }));
    }

    function track(window) {
        if (!window.normalWindow || window.transient || !window.moveableAcrossScreens) {
            return;
        }
        const key = String(window.internalId);
        windows[key] = window;
        Homes.added(record, key, identity(window.output));
        window.outputChanged.connect(() => {
            const here = identity(window.output);
            // While the monitors change KWin moves windows itself (to another monitor, or back)
            if (sending || here === null || !Homes.sameMonitors(record, monitors())) {
                return;
            }
            Homes.moved(record, key, here);
        });
    }

    // A dock brings its monitors one by one: act once they stop changing
    Timer {
        id: settleTimer
        interval: 1000
        onTriggered: {
            const where = {};
            for (const key of Object.keys(root.windows)) {
                where[key] = root.identity(root.windows[key].output);
            }
            const moves = Homes.settle(root.record, root.monitors(), where);
            root.sending = true;
            for (const [key, id] of moves) {
                const output = Array.from(Workspace.screens).find(o => root.identity(o) === id);
                const window = root.windows[key];
                console.info("window homes:", window.resourceClass, "to", output.name);
                Workspace.sendClientToScreen(window, output);
            }
            root.sending = false;
        }
    }

    Connections {
        target: Workspace

        function onWindowAdded(window) {
            root.track(window);
        }

        function onWindowRemoved(window) {
            const key = String(window.internalId);
            delete root.windows[key];
            Homes.removed(root.record, key);
        }

        function onScreensChanged() {
            settleTimer.restart();
        }
    }

    Component.onCompleted: {
        Homes.settle(record, monitors(), {});
        const all = Workspace.windows;
        for (let i = 0; i < all.length; i++) {
            track(all[i]);
        }
    }
}
