# userland image (`userland/`)

@README.md

- The boxes' first start must not install anything: `distrobox-init` runs its package setup
  (`pacman -Syy`, `pacman -Su`, its dependency list, locales) only when `/.containersetupdone` is
  missing, so the image creates it and has those packages (the list in `packages.list` is
  `setup_pacman` of distrobox 1.8.2.5, the same in 2.0.0's distrobox-init 1.8.2.6; recheck it when
  distrobox changes it). The box then starts in seconds and never upgrades itself: updates are a
  new image.
- `locale-gen` with the hosts' list (`bootc/layers/base/overlay/etc/locale.gen`): a box inherits
  `LANG` from its host, and distrobox-init generated that locale in its setup, which the image
  skips. `glibc-locales` did the same with 222 MiB of every locale. The Containerfile installs
  `glibc` again first: the Arch image's copy lacks the sources (`NoExtract`, below), and `--needed`
  leaves it alone unless `-Syu` happened to upgrade it.
- No JetBrains Mono in the image: distrobox mounts the host's `/usr/share/fonts` at
  `/usr/local/share/fonts` and its `/etc/fonts/local.conf`, so `monospace` is the host's font in the
  boxes. `ttf-jetbrains-mono-nerd` added 233 MiB of variants nothing asked for.
- The Arch image skips man pages, locales and docs (`NoExtract` in `pacman.conf`): the Containerfile
  drops those lines before installing, as distrobox-init does. Packages of the base image keep
  what was skipped.
- What the dotfiles' `pre_init_distrobox_assemble.sh` and init hooks did at every start happens
  here once: the `[cachyos]` and `[aur]` repositories and keys, openssh's systemctl hook disabled
  (a `/dev/null` link in `/etc/pacman.d/hooks`; add new ones there), `fc-cache`, and podman as a
  remote client (`99-remote.conf`: a local podman in a box deletes the host's rootless
  `pause.pid`).
- `no-auto-check-trustdb` in the keyring's `gpg.conf`: once the trust database's next check date
  passes (set from the expiry dates in the keyring), gpg wants to update it, and pacman run as the
  user (`pacman -Q`, `-Si`, `-Sl`) cannot lock `trustdb.gpg` ("Fatal: can't create lock"). GPGME then
  returns no signature and the `[aur]` database, whose signature is required, reads as unsigned:
  "aur: missing required signature", and `-Si`/`-Sl` lose `[aur]` (2026-10-27, both boxes). Any gpg
  run as root in a box (`sudo pacman ...`) did the check and hid it until the next date. pacman-key
  still checks after every `--add`, `--lsign-key`, `--populate` and `--recv-keys`, so the image is
  built with a fresh trust database.
- `podman` in the boxes is `podman-remote` (`/usr/local/bin/podman`, first in PATH). The full
  binary, even with `remote = true`, checks the host's `pause.pid` before connecting, takes the
  host's `catatonit -P` for a stale process and deletes the file ("pause.pid file refers to PID
  ... which is not a pause process"); the host's podman then starts another pause process at each
  call (four after a few tests, 2026-10-09, podman 6.1.3; the old userland box did the same).
  `podman-remote` has no rootless setup and leaves it alone.
- The package cache is removed with `rm`: `pacman -Scc --noconfirm` answers no to removing it
  (seen in the first test build); the live userland had 3.7 GB of it.
- Files go in with `install -m 644` from a bind mount, not `COPY`: the checkout's modes (664, umask
  0002 on the build server) would end up in the image (the same trap as bootc/apply-layers).
- `distrobox.ini` carries `@SERVER@`; the Containerfile writes it to the image with the `SERVER`
  build argument in its place.
- `distrobox.ini`: distrobox 2 (Go, in the host images since 2026-12-27) passes the values as
  written, split at spaces, with no shell. `userland-update` puts the UID in place of `$(id -u)`
  (`DOCKER_HOST` in `additional_flags`), which distrobox 1 expanded itself; left as it was, it came
  out as `-u )/podman/podman.sock`, podman's `--user`, and the new box did not start ("unable to
  find user", 2026-12-28). Any other expansion needs the same. Its `rm` warns about exported icons
  that are not there, each twice: harmless. `exported_bins_path` is left at its default
  (`$HOME/.local/bin`).
  Exports only happen when a box is created, which is fine: every update recreates it.
- `exported_apps` takes every desktop file the box sees whose `Exec` or `Name` has the word, `$HOME`
  included, except those already calling `distrobox-enter`: `brave` would match Origin's too, and a
  hand-made `~/.local/share/applications/brave-origin-<name>.desktop` with `--profile-directory`
  and `TryExec=brave-origin` (the host's launcher hides it; the export drops that line) comes out as
  a launcher for that profile. Launchers whose names tell what a profile is for stay out of the
  public dotfiles.
- GIO (Thunar, `gio open`) finds the applications of a MIME type in each applications folder's
  `mimeinfo.cache`, not in the desktop files: `~/.local/share/applications` has none, so its desktop
  files handle no type, and one there named like the image's (the hand-made `brave-origin.desktop`)
  hides the image's for every type. PDFs then opened in GIMP and links had no application
  (2026-12-04): what matters gets an explicit default in `mimeapps.list`. `xdg-mime` reads the
  desktop files itself and answered Brave all along: check with `gio mime <type>` in the box.
- `xdg-terminal-exec`: GLib (2.80 and later) starts `Terminal=true` apps as
  `xdg-terminal-exec COMMAND...` (no `-e`), and the boxes have no terminal, so text files did not
  open at all. `distrobox-host-exec` cannot reach the host: it is host-spawn, which needs Flatpak's
  session helper, and the hosts have no Flatpak (exit 127, nothing printed). `systemd-run --user`
  from the box reaches the host's user manager through the shared session bus, but looks the
  program up in the box: it runs `/bin/sh`, which then finds `footclient` on the host.
- `host-open` (imv and mpv, in the host images since 2026-12-19) goes the same way, with
  `ExitType=cgroup`: `gio launch` ends as soon as it has started the app, and systemd would then kill
  the app with the unit. It launches the host's desktop file, not the command, so several files
  selected in Thunar still open in one window. Its desktop files are in `/usr/local/share`, or
  installing imv or mpv in playground would fail ("exists in filesystem"); there they win over the
  packages' ones.
- Brave Origin keeps its data in `~/.config/BraveSoftware/Brave-Origin`, not Brave's `Brave-Browser`,
  and its launcher reads `brave-origin-flags.conf` (dotfiles). "Proceed with Origin for free on
  Linux" shows only once (`brave.origin.free_tier_accepted` in `Local State`): accept it before
  copying profiles from another machine, and keep that `Local State`. In a copied profile what the
  keyring encrypted (`v11`) does not survive (signed out of Google, 2026-11-02); `v10` has a fixed key.
- The push is `lib/push-image.sh` (chunkah, signature, skopeo), shared with bootc/build; prune is
  `bootc/prune userland` with `PKGS_DIR=/mnt/repo/userland`. The status page lists the registry's
  `userland` repository apart from the bootc ones (`serve/status-gen`, `USERLAND`).
- Test runs on the build server like the bootc ones: a copy of the checkout in `/var/tmp` (never
  edit `/home/admin/distro-builder`), `REPOSITORY=test/userland PKGS_DIR=/var/tmp/...`, under
  `/run/build-image.lock`, then delete the test manifests through the registry API.
