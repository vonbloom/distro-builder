// What window homes decides, without KWin (main.qml holds the KWin side): the same rules as the
// mango layer's mango-window-homes. A monitor is {id, name, x, y}: id is its identity (maker, model
// and serial number), name its connector. A window is a key (main.qml's).

const PANELS = ["eDP-", "LVDS-", "DSI-"]; // the laptop's own panel

function isPanel(name) {
    return PANELS.some(prefix => name.startsWith(prefix));
}

// Each monitor's place: "panel", or its place among the others from the left (0, 1...)
function placesOf(monitors) {
    const places = {};
    const outside = monitors.filter(m => !isPanel(m.name)).sort((a, b) => a.x - b.x || a.y - b.y);
    for (const m of monitors) {
        if (isPanel(m.name)) {
            places[m.id] = "panel";
        }
    }
    outside.forEach((m, i) => {
        places[m.id] = i;
    });
    return places;
}

function create() {
    return {
        homes: {},  // window -> identities of the monitors it was put on, the newest first
        places: {}, // monitor identity -> its place when it was last there
        known: [],  // identities of the monitors at the last settle
    };
}

function sameMonitors(state, monitors) {
    const ids = monitors.map(m => m.id);
    return ids.length === state.known.length && ids.every(id => state.known.includes(id));
}

// A new window, on a monitor (null: none, the placeholder KWin shows with no monitor)
function added(state, win, here) {
    state.homes[win] = here === null ? [] : [here];
}

function removed(state, win) {
    delete state.homes[win];
}

// The window went to another monitor while the monitors stayed the same: the user's choice (or the
// app's). A move KWin makes because the monitors changed, or one of ours, is not remembered
function moved(state, win, here) {
    const homes = (state.homes[win] || []).filter(id => id !== here);
    homes.unshift(here);
    state.homes[win] = homes;
}

// The monitors changed (and stopped changing). windows: window -> identity of its monitor (or
// null). Returns the moves, [window, monitor identity]: each window to the newest of its monitors
// that is here, or when none is (another dock) to the monitor in the place of its newest one
function settle(state, monitors, windows) {
    const present = monitors.map(m => m.id);
    const now = placesOf(monitors);
    const byPlace = {};
    for (const id of present) {
        byPlace[now[id]] = id;
    }
    const moves = [];
    for (const win of Object.keys(windows)) {
        const homes = state.homes[win] || [];
        let home = homes.find(id => present.includes(id));
        if (home === undefined && homes.length > 0 && state.places[homes[0]] !== undefined) {
            home = byPlace[state.places[homes[0]]];
        }
        if (home !== undefined && home !== windows[win]) {
            moves.push([win, home]);
        }
    }
    // Places only from a set that lost no monitor: when monitors leave one at a time, the one left
    // behind would take the first place, and windows would go to the wrong side at another dock
    if (state.known.every(id => present.includes(id))) {
        Object.assign(state.places, now);
    }
    state.known = present;
    return moves;
}
