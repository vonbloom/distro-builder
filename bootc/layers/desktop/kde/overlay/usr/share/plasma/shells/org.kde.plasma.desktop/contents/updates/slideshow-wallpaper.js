// Every desktop, on every screen, shows a slideshow of the wallpaper folders instead of a single
// picture: Plasma's own (/usr/share/wallpapers) and the user's (~/.local/share/wallpapers), the
// slideshow's default SlidePaths (preferred://wallpaperlocations), a new one every 15 minutes.
// Desktops with a picture only (org.kde.image, libplasma's default for every new desktop): another
// wallpaper plugin the user chose stays. Once per user, new or not (archlinux-kickoff-icon.js);
// the desktop of a screen plugged later gets the first screen's wallpaper from
// plasma-panels-all-screens
for (const desktop of desktops()) {
    if (desktop.wallpaperPlugin === "org.kde.image") {
        desktop.wallpaperPlugin = "org.kde.slideshow";
    }
}
