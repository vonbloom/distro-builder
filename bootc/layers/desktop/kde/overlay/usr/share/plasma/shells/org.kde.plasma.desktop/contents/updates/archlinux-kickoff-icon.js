// The application launcher (Kickoff) shows Arch's logo (archlinux-logo, in hicolor) instead of
// KDE's. plasmashell runs each update script once per user (plasmashellrc, [Updates] performed),
// on a new profile right after the default layout: so every user, new or not, once. A launcher
// with an icon the user chose is left alone. A widget's config groups start at its settings
// (libplasma's Applet::config() is the applet's "Configuration" group): ["General"] is main.xml's
for (const panel of panels()) {
    for (const launcher of panel.widgets("org.kde.plasma.kickoff")) {
        launcher.currentConfigGroup = ["General"];
        const icon = launcher.readConfig("icon", "");
        if (icon === "" || icon.startsWith("start-here")) {
            launcher.writeConfig("icon", "archlinux-logo");
        }
    }
}
