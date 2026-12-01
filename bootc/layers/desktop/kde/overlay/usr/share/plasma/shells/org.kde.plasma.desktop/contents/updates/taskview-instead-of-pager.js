// The image's Task View (distro-builder.taskview, KDE layer) in place of Plasma's pager, where the
// pager was: Plasma's default panel has one, and a panel that already has Task View keeps both.
// Once per user, new or not (archlinux-kickoff-icon.js)
for (const panel of panels()) {
    if (panel.widgets("distro-builder.taskview").length > 0) {
        continue;
    }
    for (const pager of panel.widgets("org.kde.plasma.pager")) {
        // A widget's index is its place in the panel's saved AppletOrder, which a new profile does
        // not have yet when this runs (right after the default layout): the order the widgets came
        // in, saved first, or setting the index would put Task View first
        let index = pager.index;
        if (index < 0) {
            const widgets = panel.widgets();
            index = widgets.findIndex(widget => widget.id === pager.id);
            panel.currentConfigGroup = ["General"];
            panel.writeConfig("AppletOrder", widgets.map(widget => widget.id).join(";"));
        }
        const taskView = panel.addWidget("distro-builder.taskview");
        taskView.index = index;
        pager.remove();
        break;
    }
}
