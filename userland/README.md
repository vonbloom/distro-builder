# userland image

The image of the `userland` distrobox, for the apps that change often and should not wait for a
reboot (VS Code, Brave) and those that work projects need beside them, and of `playground`, the box
for trying packages. Command line tools go in the host images (`bootc/layers/modules/dev`). The
boxes are created from the image and replaced by the next one instead of being upgraded in place:
the same contents on every machine, no first setup that installs hundreds of packages on each of
them, and a previous tag to go back to.

| File | What it is |
|---|---|
| `Containerfile` | Arch (`archlinux/archlinux:latest`) with `[cachyos]` and `[aur]`, the packages, the boxes' setup |
| `packages.list` | the packages, with what each group is for |
| `distrobox.ini` | the boxes for `distrobox assemble`: `[playground]` (image, volume, flags) and `[userland]` (plus the apps and commands exported to the host) |
| `dbus-1/services/` | D-Bus services the host's session bus starts in the box (xfconf) |
| `mimeapps.list` | default applications in the boxes (`/etc/xdg/mimeapps.list`: xdg-open, Thunar): images in the host's imv, video and audio in its mpv, PDFs, web pages and links in Brave |
| `host-open`, `applications/` | opens files with an app of the host (`/usr/local/bin`), and the desktop files that make it the boxes' imv and mpv; a host without them (KDE) uses its own default |
| `xdg-terminal-exec` | the boxes' terminal (`/usr/local/bin`): what Thunar opens in a terminal (text files in nvim) opens in a window of the host's foot server, running in the box |
| `build` | builds the image and pushes it to the registry |

The image carries `distrobox.ini` and the D-Bus services in `/usr/share/userland/`: the host reads
them from the image it creates the boxes from, so the exports always match the packages, and going
back to an older image brings back its exports too.

## Builds

`build-userland.service` runs `build` every Sunday at 15:00 Europe/Madrid (after the bootc
images, under the same lock), or by hand: the status page, or
`sudo systemctl start build-userland.service`. It pushes `<server>:5000/userland:YYYY-MM-DD` and
`:latest`, signed with the server's sigstore key, in per-package layers: a new image downloads only
the packages that changed. `bootc/prune` keeps the newest 4 dated tags. The package list of each
image is at `http://<server>/userland/userland-<date>.pkgs`, and the build sends a "New userland
image" notification with the changes since the previous one.

## Changing the packages

1. Try the package in `playground` (`playground`, then `sudo pacman -S <package>`): the same image,
   with the same repositories.
2. A command line tool, or an app that can wait for a reboot to be updated, goes in a layer of the
   host images ([bootc/README.md](../bootc/README.md)). Anything else: add it to `packages.list`, and
   to `exported_apps` or `exported_bins` in `distrobox.ini` if the host must see it. An AUR package
   must be in `aur/packages.list` too (built into `[aur]`).
3. Push, and start a build by hand if it cannot wait until Sunday.

## On the laptops

`userland-update` (in the host images) pulls `userland:latest`, reads its `distrobox.ini`, pins it
to the digest it pulled and recreates `userland` with it (`distrobox assemble create --replace`),
then installs the D-Bus services (and removes those an earlier image installed and this one no
longer ships) and removes the previous image. It leaves the box alone when userland already runs
that image (the D-Bus services are still brought in line with it), asks before replacing a
running box (the apps opened from it close; `--yes` skips the question), and `--dry-run` only
shows what it would do.
`userland-update <server>:5000/userland:<date>` goes back to an older image (the registry keeps
four). The boxes are each user's: on the bootc images, `deploy-userland` runs it at the first
login only for a user whose `~/.config/userland.conf` names the image (`IMAGE=userland`, in the
dotfiles), and `userland-update` pulls the image named there; a user without it gets no boxes (the
arkdep images always use `userland`). A user who wanted other packages would get another image
built here, under a name of its own (`IMAGE=<name>`), not a tag: the tags are this image's
versions. The host images trust the registry and require its signature (the base layer
`bootc/layers/base`, the generic overlay of `image/arkdep-build.d/depends` on arkdep).

`playground` is left alone by an update, so the experiments in it stay (it says when it runs an
older image than userland). `userland-update --playground` moves it to the image userland runs and
installs again the packages added in it (explicitly installed, not in the image), with `pacman
-Syu`; files changed in it by hand go. `--playground --dry-run` lists those packages: the
candidates for `packages.list`.

The waybar module `custom/userland` (`userland-update-status`, `wlroots-session` module of the host
images) shows 󰆧 and the number of new or updated packages when the registry has a newer image than
userland runs; a click runs `userland-update` in a terminal.

Both laptops' boxes come from the image since 2026-10-09 (before, the dotfiles' `default.ini`
assembled them from `archlinux:latest`).
