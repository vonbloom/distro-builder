// Dolphin pinned in the task managers, as itself: Plasma's default launchers pin
// preferred://filemanager, the handler of inode/directory, which a home can give to another app
// (Thunar, from the userland box). In its place when there, else first. Once per user, new or not
// (archlinux-kickoff-icon.js); a user who unpins it later keeps it unpinned
const DOLPHIN = "applications:org.kde.dolphin.desktop";
// The task manager's own default (its main.xml), when the panel never changed it
const DEFAULT_LAUNCHERS = ["applications:systemsettings.desktop", "applications:org.kde.discover.desktop",
    "preferred://filemanager", "preferred://browser"];

for (const panel of panels()) {
    for (const type of ["org.kde.plasma.icontasks", "org.kde.plasma.taskmanager"]) {
        for (const tasks of panel.widgets(type)) {
            tasks.currentConfigGroup = ["General"];
            // A list as default: KConfig splits the entry as a list
            let launchers = tasks.readConfig("launchers", []).map(String).filter(url => url !== "");
            if (launchers.length === 0) {
                launchers = DEFAULT_LAUNCHERS.slice();
            }
            if (launchers.includes(DOLPHIN)) {
                continue;
            }
            const at = launchers.indexOf("preferred://filemanager");
            if (at >= 0) {
                launchers[at] = DOLPHIN;
            } else {
                launchers.unshift(DOLPHIN);
            }
            tasks.writeConfig("launchers", launchers);
        }
    }
}
