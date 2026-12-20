# bootc images (`bootc/`)

[bootc](https://github.com/bootc-dev/bootc) images of the hosts, in place of arkdep's, based on the
Arch image of [bootcrew/mono](https://github.com/bootcrew/mono). The T480 runs bootc since
2026-10-08 and the P14s since 2026-12-14. `../install` sets the schedules: since 2026-12-15 weekly
`t480-kde` (the T480 with KDE Plasma) and `p14s-mango` (the P14s with mangowm), what the laptops
run; `t480` and `p14s`, with sway, are built by hand. Implementation notes and pitfalls:
`AGENTS.md` in this directory.

- `layers/`: what goes into the images, one directory per layer (`docs/layers.md`): `base` (boot,
  administration, neovim and btop among its tools, the registry and bootc updates),
  `modules/laptop` (power, Wi-Fi, Bluetooth), `modules/workstation` (the userland box, podman,
  backups, Syncthing), `modules/dev` (the P14s's command line tools: the language servers of nvim,
  ripgrep, pandoc), `modules/flatpak` and
  `modules/wlroots-session` (what the sway and mango sessions share: waybar, the menus, mako, the
  lock, the light/dark switch, the portals, imv and mpv), `desktop/sway`, `desktop/mango` and
  `desktop/kde`, and `host/<host>` (hardware, hostname). Each has what it needs of
  `packages.list`, `aur.list` (packages of the [`[aur]` repository](../aur/README.md)) and `overlay/`
  (files copied to `/`); a host's `layers.list` names the layers of its image in order.
  A variant of a machine is a host of its own that names the machine's directory among its layers
  (`t480-kde`: `host/t480` with `desktop/kde` instead of `modules/wlroots-session` and
  `desktop/sway`). Taken from the arkdep recipes on 2026-10-18 (`image/arkdep-build.d`, which no
  machine runs since 2026-12-14).
- `Containerfile`: CachyOS v3 repositories (`layers/base/pacman.conf`) and `linux-cachyos`;
  `bootc` from the `[aur]` repository (`aur/local/bootc`: pinned version, no SELinux); composefs
  backend.
- `apply-layers`: installs each layer's packages and copies its overlay, then presets and
  locale-gen.
- `build`, `prune`: build, rechunk and push; retention in the registry.
- `install`: installs an image from the installer ISO (`/root/install`), on a whole disk or keeping a
  `/home` partition (see below).

## Building and updates

- `bootc/build <host>` builds `bootc/Containerfile` (which installs `bootc` from `[aur]` and
  applies the host's layers with `apply-layers`), splits the image into per-package layers
  with [chunkah](https://github.com/coreos/chunkah) and pushes it to the registry with skopeo
  (the compressed layers as chunkah writes them) as `<recipe>:candidate`. An image with more than
  20 % fewer packages than the previous one is not pushed (a stage of the recipe that installed
  nothing; `ALLOW_FEWER_PACKAGES=1` for a recipe that drops packages on purpose).
- `bootc/test` then tests the candidate in VMs (QEMU, KVM, UEFI), checked over SSH: installed
  new (pulled as the clients would, signature checked), then updated by `bootc-update` to the
  current `latest` made to fail its boots, which must bring the candidate back by itself (boot
  counting, below); and as an update: the current `latest` installed, given a machine's local
  state (a user, the hostname, an edited file, a port opened with `fw`, a file in `/var`),
  switched to the candidate with `bootc switch` and rebooted. An image with Plasma (`t480-kde`)
  also goes through `bootc/test-desktop`: a new user's first login, two screens, headless, in a
  container of the image (about a minute), which must load the KDE layer's widgets, update
  scripts and KWin script without errors and show the image's defaults (Kickoff's logo, Task View, Dolphin, the
  slideshow, the panel copied to the second screen, the tray's update indicator). Only when they
  all pass (no failed unit, the local state kept, the old image as the rollback, the update
  counted and marked good, the desktop's checks) do
  `<recipe>:YYYY-MM-DD` and `<recipe>:latest`, the tag the bootc systems follow,
  name it, and the package list goes to `/mnt/repo/bootc/<recipe>/` for the notification. After a
  failed test `latest` stays where it was, the candidate stays in the registry for review, the
  serial logs are `http://<server>/bootc/<recipe>/candidate.log` and `candidate-update.log`, and
  the desktop's checks, logs and screenshot are in `candidate-desktop/` (`results`,
  `plasmashell.log`, `desktop.png`). The tests catch what breaks the boot, the update (initramfs,
  composefs, the `/etc` merge, failing units, emergency mode) or our desktop's defaults, not
  hardware drivers, nor what needs a pointer (hovers, clicks).
- A candidate that failed through the test's fault, not the image's (read `candidate.log` and
  `candidate-update.log` first), can be promoted by hand, as root from the server's checkout:
  `. lib/push-image.sh && tag_image <host> candidate <YYYY-MM-DD> latest`, then
  `mv /mnt/repo/bootc/<host>/candidate.packages /mnt/repo/bootc/<host>/<host>-<YYYY-MM-DD>.pkgs`
  (the date of the candidate's build: its `org.opencontainers.image.version`). Never for a
  failure of the image itself: fix it and build again.
- A failed build is retried once, half an hour later; only the second failure is notified.
- Each image is signed with the build server's sigstore key when pushed; the signature lives in
  the registry next to it (`sha256-<digest>.sig`), and the bootc systems refuse an unsigned image
  of `<server>:5000` (`/etc/containers/policy.json` and `registries.d/50-distro-builder.yaml`
  of the base layer, the same files as the arkdep recipes' generic overlay; public key
  `keys/distro-builder-sigstore.pub` copied to `/etc/pki/containers/distro-builder.pub`).
  The status page marks each image "signada" or "sense signar". A build without the signing key
  fails instead of pushing an image the clients would refuse. To check a policy by hand, with
  skopeo in a container:
  `skopeo copy --policy P --registries.d D --src-tls-verify=false docker://<server>:5000/t480:latest dir:/tmp/x`
  (an unsigned image: "A signature was required, but no signature exists").
- `bootc/prune <recipe>` keeps the newest 4 dated images (`KEEP`), with their signatures, deletes
  the signatures of images no tag names any more (a second build of the same day replaces the
  image of that date), and garbage-collects the registry (`--dry-run` shows what it would do). Both run under the same lock as the arkdep builds, one at a time.
- Scheduled weekly by `build-bootc@<recipe>.timer` for the recipes in `BOOTC_RECIPES` of
  `install` (default `t480-kde p14s-mango`); run it now, for any recipe, with
  `sudo systemctl start build-bootc@p14s` and follow it with `journalctl -fu build-bootc@p14s`.
- On a bootc system `bootc-update.timer` (after boot and every 4 hours, skipped away from home)
  downloads and stages the newest image of its tag; it starts on the next boot. A notification says
  so, once per image and session, on every desktop. The waybar indicator (`arkdep-update-status`,
  same module as arkdep's) shows a staged image with its package changes; a click (or `sudo
  bootc-update`) looks for a newer one now. KDE's tray: [below](#the-kde-image-t480-kde).
- Firmware: `fwupd-refresh.timer` keeps fwupd's list of LVFS releases fresh; `fwupdmgr
  get-updates` shows what is pending and `sudo fwupdmgr update` (or Discover, on KDE) applies it.
  The updates that run at boot (BIOS, EC, Intel ME) go to the ESP, which only fwupd gets
  read-write; fwupd holds them back while the lid is closed: open it, on AC power. On sway and
  mango a waybar indicator (a chip with the count, hidden when there are none) lists them in its
  tooltip, and a click runs `sudo fwupdmgr update` in a terminal; on KDE, Discover's notice in the
  tray.
- Which image each boot started: `journalctl -u bootc-log-boot` (bootc 1.17.6 on), one line per
  boot with the image, its digest and its version. Every image shares the journal, so it keeps
  that history across updates and rollbacks (as far back as its 1 GiB cap allows).
- Boot counting: an update gets three tries. Its boot entry is renamed `...+3.conf` when bootc
  applies it at the shutdown (`bootc-boot-count`, in `bootc-finalize-staged.service`);
  systemd-boot takes a try at each boot of it, and `systemd-bless-boot` marks it good (drops the
  counter) once a boot ends without a failed unit (`systemd-boot-check-no-failures`). After three
  boots that do not (a hang or emergency mode needs the power button each time) systemd-boot boots
  the previous image again by itself. `bootc-update` does not stage the failed image again, and it
  and the waybar indicator (red) report it; the next build that passes its tests replaces it.
- The registry (`serve/distro-registry.container`, `registry:2`, storage in `/mnt/repo/registry`)
  serves plain HTTP on port 5000; the images list it as insecure in
  `/etc/containers/registries.conf.d/50-distro-builder.conf`. A bootc system follows a recipe with
  `bootc switch <server>:5000/<recipe>:latest` and updates with `bootc upgrade`.
- `bootc/install` installs an image from the installer ISO, on a whole disk or keeping a `/home`
  partition: see [below](#installing-a-bootc-image).

## Installing a bootc image

`bootc/install` (on the installer ISO as `/root/install`) installs a host's image from the
registry, in one of two ways. From another Arch live system, or a copy of the script, give it
the registry: `REGISTRY=<server>:5000` (the ISO's copy has it).

- **A whole disk** (`--disk`, a new machine; everything on the disk is lost): GPT with a 1 GiB ESP,
  a swap partition the size of the RAM (hibernation), an ext4 root (`--root-size`, 64 GiB) and an
  ext4 home on the rest.
- **Keeping a home partition** (`--root`, `--esp`, `--home`, `--swap`: a reinstall): only the root
  partition is formatted; the ESP is reused (other loaders stay) and the home partition is mounted
  at `/var/home` untouched.

Either way the root is ext4 with fs-verity, systemd-boot comes first in the firmware boot order
with its menu hidden (below), the swap is enabled with `resume=`, and the user (UID 1000, the arkdep installer's
groups) gets the password asked; root stays locked (sudo). The host comes from the machine model
(`20Y1` p14s, `20L5`/`20L6` t480) or a menu of the registry's images, the hostname from the image
(`--hostname` to change it), and Wi-Fi networks joined in the live system are copied. On a whole
disk, `--dotfiles <git URL>` clones the user's dotfiles into `~/.dotfiles` (before anything is
formatted: a wrong URL stops there), and the first login runs their `./install`, before the
desktop starts (`deploy-userland`, workstation module). Every answer can be given as an option
(`bootc/install` header); `iso/test-install` runs both ways unattended in a VM (see
[iso/README.md](../iso/README.md)).

Before, on the old system:

1. Back up what cannot be lost: the root partition is formatted (the home partition is not, but a
   wrong partition name would be).
2. Keeping the home: the user's directory on the home partition must belong to UID 1000 (`--uid`
   otherwise); note the partitions with `lsblk -f`.

Install:

1. Download the installer ISO, check its signature and write it to a USB stick (the whole device,
   e.g. `/dev/sda`, not a partition: `TRAN` says `usb`; everything on it is lost):

   ```sh
   curl -O http://<server>/iso/sha256sums.txt -O http://<server>/iso/sha256sums.txt.sig
   iso=$(awk '{ print $2 }' sha256sums.txt); curl -O "http://<server>/iso/$iso"
   gpg --dearmor < ~/Projectes/distro-builder/keys/distro-builder.asc > distro-builder.gpg
   gpgv --keyring ./distro-builder.gpg sha256sums.txt.sig sha256sums.txt && sha256sum -c sha256sums.txt
   lsblk -d -o NAME,SIZE,TRAN,MODEL
   sudo dd if="$iso" of=/dev/sdX bs=4M oflag=direct conv=fsync status=progress
   ```

2. Boot it in UEFI mode (ThinkPad: F12; Secure Boot off).
3. Network: a cable, or `iwctl station wlan0 connect <SSID>` (the installer offers it too).
4. Run the installer. It shows what it will format and asks to confirm, then the user's password
   twice:

   ```sh
   /root/install --disk /dev/nvme0n1 \
       --dotfiles https://github.com/vonbloom/dotfiles.git # a whole disk
   /root/install --root /dev/nvme0n1p3 --esp /dev/nvme0n1p1 --home /dev/nvme0n1p4 \
       --swap /dev/nvme0n1p2                              # the T480: keep its home partition
   ```

   It stops before formatting anything if a partition or the user's directory is wrong, and can be
   run again after a failure.
5. Reboot and remove the USB stick.

First session:

1. A machine with backups put back on a new disk: first `restic-backup --setup <file>` from tty2
   (Ctrl+Alt+F2, before any desktop session), then reboot ([Backups](#backups)).
2. Log in on tty1: sway starts (`t480-kde`: SDDM, the [KDE image](#the-kde-image-t480-kde)).
3. If the home partition has an older `~/.dotfiles` checkout, update it (`git stash` local changes
   first) and restow: `cd ~/.dotfiles && git pull && ./install`. A new home has the dotfiles of
   `--dotfiles`, already installed by the first login.
4. `systemctl --user start deploy-userland` creates `playground` and `userland` and exports the
   apps, for a user whose `~/.config/userland.conf` names the userland image (`IMAGE=userland`, the
   dotfiles' `userland` package); a user without it gets no boxes. It runs by itself when the user
   manager starts (the first session after boot, SSH too), which on a home with older dotfiles
   happened before step 3. It takes minutes: do not log out or reboot until the "Sistema a punt"
   notification (an interrupted box is created again at the next login).
5. Check: `sudo bootc status` (the image and its tag), `systemctl --failed`.
6. A home from another system can hold user configs that win over the image's: move them aside
   (the T480's Artix home had `~/.config/rofi/config.rasi` with its own theme, GTK 3/4
   `settings.ini` and `gtk.css`, a full `~/.config/pipewire/pipewire.conf` and links to old
   dotfiles). Compare `ls ~/.config` with the P14s, which has none of them.

Afterwards, updates are staged by `bootc-update.timer` and shown by the waybar indicator (see
above), and start on the next boot. The boot menu lists each image as `Arch Linux (<recipe> <tag>)`
with the previous one as a fallback, which systemd-boot also boots by itself after three failed
boots of a new image (boot counting, above); `sudo bootc rollback` makes the previous one the
default. The menu is hidden (`timeout 0` in the base layer's `loader.conf`; since 2026-10-19, 5 s
less on every boot): hold Space while the machine starts, or choose *Reinicia al menú d'arrencada*
in the power menu (`$mod+Shift+e`, `systemctl reboot --boot-loader-menu=0`), which shows it once
with no timeout. `bootc install` copies that file to the ESP and updates never touch it, so a
machine keeps the `loader.conf` of its install until it is changed by hand:
`sudo unshare -m sh -c 'mount -o remount,rw /boot && sed -i "s/^timeout .*/timeout 0/" /boot/loader/loader.conf'`
(the ESP is mounted read-only; the remount only applies inside `unshare`).

## The session

What the sway session sets up for the user (the sway layer and the `wlroots-session` module; the
arkdep images have the same; mango's: [below](#trying-mangowm-p14s-mango); the KDE image:
[below](#the-kde-image-t480-kde)):

- Logging in on tty1 starts sway (`/etc/zsh/zlogin`; a `~/.config/zsh/.zlogin` turns it off) and
  unlocks gnome-keyring, the Secret Service Brave and VS Code use from the userland box.
- Thunar opens SMB shares (`smb://<host>/<share>`, the password kept in the keyring), and a
  `smb://<host>/<share>/<folder> <name>` line in `~/.config/gtk-3.0/bookmarks` adds one to its side
  pane. The file dialogs of the other apps (Brave's is xdg-desktop-portal-gtk's, on the host) are
  local-only: no *Connecta al servidor*, and `smb://` bookmarks stay hidden. They reach a share
  only once Thunar has mounted it, under *Altres ubicacions*. A local folder synced to the share
  (Syncthing) is the way to save into one straight from a file dialog.
- `$mod+F1` lists the shortcuts of the running sway config. `$mod+Shift+e`, or waybar's power
  button, opens the power menu: lock, log out, suspend, hibernate, reboot (also to the boot
  menu), power off and the light/dark switch, which `$mod+Shift+t` toggles too.
- Waybar's music module shows what this machine's squeezelite (a Lyrion player, run from the
  userland box by a user unit of the dotfiles) plays: artist and title, with the album and the
  time in its tooltip. A click plays or pauses, a right click skips to the next track. It is
  hidden while nothing plays or no squeezelite is connected to a server.
- darkman turns the desktop light at sunrise and dark at sunset (location in
  `/etc/xdg/darkman/config.yaml`): the apps' colour scheme, the GTK theme, rofi, mako and the
  wallpaper folder. Waybar, foot and VS Code stay dark.
- The desktop's font is Adwaita Sans, GTK's: in the bar (medium weight, every digit as wide as the
  others), rofi, the notifications, the lock screen and the apps of the userland box. The terminal
  keeps JetBrains Mono, and web pages their own fonts.
- swayidle locks the screen after 10 minutes and, on battery only, suspends after 15. The lock
  screen (`lock-screen`, also the power menu's) shows each monitor's wallpaper and swaylock's
  ring in the middle, also before typing. A minute after a lock (swayidle's or the menu's) the
  screens turn off, and a key or a movement turns them on. The lid suspends only on battery: on the
  charger or the dock, closing it does nothing. logind never suspends an idle machine by itself.
- `podman-cleanup.timer` (user, monthly; workstation module, so the KDE image too) removes images no
  container used for 30 days, and the old VS Code server versions and extension downloads of the dev
  containers; never containers or volumes.
- The journal is capped at 1 GiB.

## Backups

`restic-backup` (workstation module, so the KDE image too) backs up every home, the users'
accounts and the machine's own state (`/etc/restic`, `/etc/systemd/network`,
`/etc/NetworkManager/system-connections`, `/etc/nftables.d`, `/etc/ssh`, `/var/lib/iwd`,
`/var/lib/bluetooth`) to the machine's [restic](https://restic.net) repository on a REST server
(restic's `rest-server`, append-only: a machine adds snapshots and can never delete one; the server
forgets and prunes them, and reports a machine that stopped backing up). It replaces btrbk's local
snapshots of `~/.gnupg`, and `restic-backup --setup` puts a machine back as it was (a reinstall, a
new disk: below). The dotfiles are no substitute: they set up any machine from scratch, but hold
neither data nor state.

- **When:** `restic-backup.timer` tries every hour and backs up once a day, at home (the server
  answers) and on AC power. Now, whatever the last one: `restic-backup` (as root: run by a user,
  it asks sudo itself). Each run, with what it added: `journalctl -u restic-backup`. The first
  backup creates the repository.
- **The repository** and its passwords are in `/etc/restic/env` (root, mode 600); a machine without
  it does not back up:

  ```sh
  RESTIC_REPOSITORY=rest:http://<server>:8000/<machine>/
  RESTIC_REST_USERNAME=<machine>
  RESTIC_REST_PASSWORD=<the machine's password on the server>
  RESTIC_PASSWORD=<the repository's password>
  ```

  Both passwords are needed to restore: keep them somewhere other than the machine (`--export`,
  below).
- **Setting a machine up:** `restic-backup --setup <file>`, with a file of those four lines, checks
  that the server answers and takes the passwords, installs it as `/etc/restic/env`, and, if the
  repository has snapshots, shows the newest and asks to put it back:
  - the accounts this machine lacks, with their UID, groups and password (each backup keeps the
    users' accounts; a snapshot from before that brings back their homes only, under their UID);
  - the homes (`/home/<user>` of an arkdep snapshot to `/var/home/<user>`); a file of the same name
    is replaced, nothing is deleted;
  - the machine's state; of `/etc/ssh` only the host keys (the rest is the image's).

  With no desktop session open (its apps would write over what comes back: it refuses), from a
  text console (Ctrl+Alt+F2), then reboot. Until it ends no backup runs, so that a half-restored
  home never becomes the newest snapshot. A new machine, or an empty repository: it installs the
  file, and the timer backs up from then on.

  Putting a machine back (a reinstall, a new disk): with its file (from `--export`, or written from
  wherever the passwords are kept), `install --disk` without `--dotfiles` (they come back with the
  home), then at the first boot, before any desktop session:

  ```sh
  lsblk; udisksctl mount -b /dev/sdX1                         # says where it mounts the stick
  restic-backup --setup <stick>/restic-<host>.env             # shows the snapshot, asks
  restic-backup --setup <stick>/restic-<host>.env <stick>/restic-<host>   # or, without the server
  reboot
  ```

  After it, as the user: `cd ~/.dotfiles && ./install` links what the dotfiles gained since that
  home last ran it (`userland.conf` among them: without it there are no boxes). The userland boxes
  are not in the backup: `deploy-userland` creates them at the next login, or now when run by hand.
- **A copy on a USB stick:** `restic-backup --export <directory>`, before a reinstall or now and
  then, leaves there all that putting the machine back needs:
  - `restic-<host>.env`, the settings file;
  - `restic-<host>`, a copy of the repository with every snapshot (the next export adds only the new
    ones), read back whole to check it. While a machine is reinstalled the server's is otherwise the
    only copy. It is restic's, with the same password; any filesystem will do, FAT32 too;
  - what the user's executable `~/.config/restic/export <directory>` writes, run first, in the
    user's session (the dotfiles' one adds the GnuPG keys, `gpg-backup`).

  It copies the snapshots there are: `restic-backup` first, for one of now. Whoever has the stick can
  read the backups (the password is in the settings file): keep it like a key, or encrypt it (LUKS).
- **Left out:** what the system makes again by itself (`/usr/share/restic/excludes`: `.cache`, the
  trash, the boxes' and containers' storage, the browsers' and VS Code's caches under `.config`),
  every directory with a `CACHEDIR.TAG`, and what the machine (`/etc/restic/excludes`) and each user
  (`~/.config/restic/excludes`, the dotfiles' `restic` package) add: restic patterns, one per line,
  relative to each home (absolute ones only in the machine's file). A pattern ending in `/*` leaves
  out a directory's contents, never a file of that name (`Projectes/*/build/*` keeps the script
  `bootc/build`). Leave a user directory out that way too (`Baixades/*`): one that is missing after
  a restore makes the login's `xdg-user-dirs-update` point it at the home itself. Also, without a
  word, what is on another filesystem inside the home: a mount, and on btrfs a subvolume, which
  comes back as an empty directory.
- **Before the backup**, a user's executable `~/.config/restic/pre-backup` runs as that user, without
  the passwords in its environment: a database dump into the home, say (a database's files copied
  while it writes them may not restore). If it fails, the backup still runs and the unit fails.
- **Looking into them and restoring files:** `restic-backup <command>` runs a restic command on the
  machine's repository, as root with its settings (`restic-backup help` lists the commands; Tab
  completes them in zsh):

  ```sh
  restic-backup snapshots                            # each day's snapshot
  restic-backup ls latest ~/Documents                # what one holds
  restic-backup diff <snapshot> <snapshot>           # what changed between two
  mkdir -p /tmp/restic
  restic-backup mount --allow-other /tmp/restic      # every snapshot as folders, until Ctrl+C
  restic-backup restore latest --target /var/tmp/restore --include ~/Documents/factura.pdf
  ```

  The mount keeps each file's permissions: a user reads their own files there and copies them back
  as their own. A restore keeps owners and modes: copy the files back from
  `/var/tmp/restore`. The P14s's snapshots from arkdep hold `/home/roger` (`/var/home/roger` on
  bootc). `restic-backup backup` is refused: restic's own backup, of other paths, would become the
  latest snapshot, the one a restore takes. The REST server refuses a `forget` from the machine:
  removing a snapshot is the server's job.
- The P14s's homes and state (2026-12-11): 7.7 GiB read, 4.9 GiB stored; a daily run adds what
  changed.

## The KDE image (`t480-kde`)

The T480 with KDE Plasma instead of sway (`desktop/kde`), and Flatpak (`modules/flatpak`); the
rest as `t480`: the same base, laptop and workstation layers (the userland box, podman) and
hardware. What differs:

- SDDM, on Wayland, is the login screen, and the Plasma session starts from it.
- NetworkManager, for Plasma's network applet, replaces systemd-networkd and iwd (both left
  disabled; iwd's saved networks stay in `/var/lib/iwd`). Wi-Fi networks are joined again from the
  applet, and a WireGuard tunnel of networkd (`/etc/systemd/network`) is created again in
  NetworkManager (its settings import a wg-quick `.conf`).
- KWallet is the Secret Service (Brave and VS Code of the userland box, with the dotfiles'
  `--password-store=gnome-libsecret`), unlocked at the SDDM login by `pam_kwallet5`.
- Flatpak apps come from Flathub, set up by the package: Discover (its Flatpak and fwupd
  backends; no pacman backend), or `flatpak install flathub <app>` (system-wide, the password of a
  `wheel` user). They live in `/var/lib/flatpak`, kept by every update and rollback, and are
  updated daily (`flatpak-update.timer`). Permissions: System Settings, *Flatpak*.
- Brave and KRDC (KDE's Remote Desktop client, for a Windows machine over RDP) come preinstalled as
  Flatpaks (Flathub's, verified by brave.com and by KDE): the image lists them in
  `/usr/share/flatpak/preinstall.d`, and `flatpak-preinstall.timer` installs them a couple of minutes
  after boot, or within 15 minutes of the network coming up (a new install has no Wi-Fi until it
  is joined in the applet). An image that stops listing an app removes it; an app the user
  uninstalls is not installed again.
- The application launcher shows Arch's logo instead of KDE's, set once for every user, new or
  not (a Plasma update script); an icon the user chose stays.
- Plasma and SDDM speak the system's language (Catalan, `/etc/locale.conf`), unless a home from an
  older Plasma has `~/.config/plasma-localerc`, whose `[Formats]` `LANG` wins (the T480's, from
  2023, said `en_US.UTF-8`): change it in System Settings, *Region & Language*, or delete the file.
- When `bootc-update` has staged a new image, an icon in the system tray says so (the reboot arrows
  with a dot in the accent colour; its tooltip has the package changes), and its popup reboots (Plasma's prompt) or looks for a newer image now (*Comprova ara*,
  the password of a `wheel` user); a notification tells it once too. The same icon, a warning,
  tells when a new image did not boot (boot counting, above). Otherwise the icon is hidden. What
  sway's waybar indicator shows; nothing shows a newer userland image: run
  `userland-update --dry-run`.
- Task View (*Visualització de tasques* in the widget list) in place of Plasma's pager: a panel
  button like Windows 11's, the icon of the virtual desktops at the size of the pinned apps. The
  pointer on it brings up the desktops in a row, each with the icons of its windows (a click goes
  to one, a cross closes it), and *Nou escriptori* on the right adds one; a click opens Plasma's
  overview, with its own bar of desktops. Swapped once for every user, new or not, where the
  pager was (a Plasma update script); a panel can get the pager back from the widget list.
- Dolphin pinned in the task manager, once for every user (an update script): Plasma's default
  pins the default file manager, which a home from sway can have set to Thunar (the userland box).
- The taskbar on every screen: a screen without a panel gets a copy of the first screen's panels,
  widgets and settings included, and its wallpaper, at login and when it is plugged in
  (`plasma-panels-all-screens.service`). Once per screen: a panel removed from a screen stays
  removed (`~/.config/plasma-panels-all-screensrc` lists the screens done), and Plasma itself
  brings a screen's panel back when the screen returns.
- Windows go back to their monitor. Undocked, they all go to the laptop panel; docked again, each
  one goes back to the monitor it was on, recognised by its serial number, and one moved by hand to
  another monitor goes back to that one. At another dock a window goes to the monitor in the same
  place (the panel, or the first, second... monitor from the left), and from then on that dock
  keeps its own arrangement: the rules of mango's `mango-window-homes` (below). Each window keeps
  its virtual desktop. KWin alone brings windows back only when exactly the same monitors return,
  and the script does not outlive a restart either (the windows are new). It is a KWin script, on
  for every user: *Finestres al seu monitor* in System Settings, *Gestió de finestres*, KWin's
  scripts page, turns it off.
- The wallpaper is a slideshow of the wallpaper folders, a new picture every 15 minutes: Plasma's
  (`/usr/share/wallpapers`) and the user's own (`~/.local/share/wallpapers`, subfolders included).
  Set once for every user on the desktops that had a single picture (an update script); a desktop
  can get another wallpaper from its context menu.
- The account locks for 10 minutes after 10 wrong passwords in a row (Arch's default: 3), at the
  lock screen as anywhere; Plasma's lock screen only says that unlocking failed.
- The global theme follows the day: Breeze by day, Breeze Dark from sunset (Plasma's *Automàtic*,
  for every user unless they pick a theme), at the night light's times; it switches when the user
  has been idle for 5 minutes.
- Night light from sunset to sunrise (4000 K at night), at the same place as sway's wlsunset:
  System Settings, *Llum nocturna*, changes it for a user.
- Power: Plasma's own settings (powerdevil) handle the lid and idle, not swayidle. On AC power (the
  dock or a charger) the laptop never suspends by itself, idle or with the lid closed, as on sway;
  on battery, Plasma's defaults (suspend after 10 idle minutes, and when the lid closes). System
  Settings, *Gestió d'energia*, changes it for a user.
- Between the login screen and the desktop the screen stays black: no splash screen (Plasma's logo;
  locked, System Settings cannot bring it back) and not the firmware's logo again (`fbcon=nodefer`,
  `AGENTS.md`).

Building: weekly (`BOOTC_RECIPES` of `install`, since 2026-12-15); now, `sudo systemctl start
build-bootc@t480-kde` on the server, or the status page. Installing: `/root/install --host t480-kde
...` (the model only picks `t480` by itself), or switching an installed T480, from either image to
the other:

```sh
sudo bootc switch <server>:5000/t480-kde:latest   # back: <server>:5000/t480:latest
systemctl reboot
```

The home is the same: sway and Plasma keep their configuration side by side, and the userland box
stays. Whatever a user changes in Plasma lives in their home (`~/.config`, `~/.local/share`):
updates and rollbacks never touch it, nor does a reinstall that keeps the home partition (`--home`);
only `--disk` formats it, so back the home up before that. The keyring differs, though: Brave and VS
Code encrypt their saved passwords and sessions with a key kept in the keyring, gnome-keyring on
sway and KWallet on KDE. Without the same key in KWallet, Brave starts logged out with no saved
passwords (and the same back on sway once KDE made new ones). Copy the keys once, before the first
KDE session runs Brave or VS Code:

1. On sway (gnome-keyring unlocked), list them with their secrets:
   `secret-tool search --all --unlock xdg:schema chrome_libsecret_os_crypt_password_v2`
   (one per app: `application = brave`, VS Code's...).
2. On KDE, store each with the same label and attributes, pasting its secret:
   `secret-tool store --label='<label>' xdg:schema chrome_libsecret_os_crypt_password_v2 application <app>`.

## Trying mangowm (`p14s-mango`)

The P14s with [mangowm](https://mangowm.github.io) in place of sway: logging in on tty1 starts
mango. The session around it is sway's (`modules/wlroots-session`: waybar, rofi's menus, mako, the
lock, the light and dark themes, the portals), but sway itself is not in the image: if mango fails,
log in on tty2 and switch back to `p14s` (below).

It builds weekly (`BOOTC_RECIPES` of `install`, since 2026-12-15); now, `sudo systemctl start
build-bootc@p14s-mango` on the server, or the status page. `p14s` no longer builds weekly: before
going back to it, build it by hand, or the machine gets the last image built. On the P14s (the
home is the same):

```sh
sudo bootc switch <server>:5000/p14s-mango:latest   # back: <server>:5000/p14s:latest
systemctl reboot
```

The shortcuts are sway's (`$mod+F1` lists them), except:

- **Workspaces** are mango's tags: each monitor has its own ten, so `$mod+2` changes only the focused
  monitor. `$mod+Tab`, or four fingers up on the touchpad, shows them all, with the bar still above
  them.
- **Layouts** replace sway's containers, one per tag: `$mod+e` main window and stack, `$mod+s` a
  scrolling strip, `$mod+w` tabs, `$mod+n` the next one; the bar shows the current one as an icon
  beside the tags. `$mod+b` and `$mod+v` choose the split only in the `dwindle` layout, the closest
  to sway's. There is no focus on a parent container (`$mod+a`), and `$mod+space` goes to the
  previous window.
- **Focus** follows the pointer, also to the other monitor, without a click. Moving it with the
  keyboard (`$mod+` arrows, the monitor keys) takes the pointer to the middle of the window;
  `$mod+space` and the workspace keys leave the pointer where it is, and the next movement gives
  the focus to the window under it.
- **Monitors that come back**: undocked, every window goes to the laptop panel and keeps its tag
  number (the windows of both monitors' tag 1 end up together on the panel's). Docked again,
  `mango-window-homes` sends each window back to the monitor it was on, recognised by its serial
  number, and to its tag; one moved by hand to another monitor goes back to that one. At another
  dock a window goes to the monitor in the same place (the panel, or the first, second... monitor
  from the left), and from then on that dock keeps its own arrangement. For those places to be the
  desk's, the other dock's monitors need a rule in `host.conf` like the Dells': without one mango
  lines them up in the order they appear.
- **Wallpaper**: each monitor has its own slideshow, a new image every 5 minutes with a fade
  (wpaperd), from `~/.local/share/wallpapers/dia` by day and `nit` by night (the whole folder when
  they are missing); at sunrise and sunset every monitor fades at once to an image of the other
  folder. `$mod+Shift+w` puts the chosen image on the focused monitor, where it stays until the
  next light/dark switch.
- **Look**: rounded corners, and the windows without focus (those on the other monitors too) a
  little transparent, the wallpaper showing through; `unfocused_opacity=1.0` in `local.conf`
  (below) makes them opaque.

Options to try go in `~/.config/mango/local.conf`, without building anything (the header of
`/etc/mango/config.conf` says how): `animations=0`, `border_px=2` with `focus_color=0x88c0d0ff`,
`blur=1`...

## Building and testing on a workstation

```
podman build --no-hostname -f bootc/Containerfile --build-arg RECIPE=p14s \
    --build-arg SERVER=<address> -t localhost/p14s-bootc .
bcvk to-disk --composefs-backend --bootloader systemd --filesystem btrfs --format qcow2 \
    --disk-size 30G --target-transport containers-storage localhost/p14s-bootc disk.qcow2
```

`bcvk` (release binaries at github.com/bootc-dev/bcvk) installs the image to a disk image from an
ephemeral VM, rootless. Boot the disk with QEMU + OVMF like `iso/test-vm`.

The whole pipeline (build, test, push) runs locally too, as root with KVM, against a local registry:
`SERVER=<address> REGISTRY=127.0.0.1:5000 PKGS_DIR=... AUR_SERVER=... AUR_SIGLEVEL=Never
ALLOW_UNSIGNED=1`, and on Arch the OVMF paths in the header of `bootc/test`. On the server, test
runs go to `REPOSITORY=test/<recipe> PKGS_DIR=/var/tmp/...` from a copy of the checkout (`git
ls-files -z | tar --null -T - -c...`; editing `/home/admin/distro-builder` would make its `git pull
--ff-only` fail); delete the test manifests through the registry API afterwards.

### The boot splash

The laptop module has two Plymouth themes of its own, `arch-pearls` and `arch-spinner`; the one in
use is named in its `overlay/etc/plymouth/plymouthd.conf`. It is in the initramfs, so another one
needs a new image. On a laptop, without building anything:

```
bootc/layers/modules/laptop/splash/preview                # the one in use, full screen, 20 s
bootc/layers/modules/laptop/splash/preview arch-spinner 10
```

`splash/gen`, beside it, makes the images of `arch-pearls`.

## Results (VM, bootc 1.17.0, bcvk 0.21.0, 2026-10-07)

These tests compiled bootc in the Containerfile (since replaced by the `[aur]` package).

- The image matches the arkdep p14s image: same 520 packages and versions except the arkdep stack
  (bootc adds `composefs`, `ostree`, `skopeo`), same enabled system and user units. 4.1 GB.
- Install: ESP + btrfs root, systemd-boot, ~2 min. Boots to sway with waybar (autologin added by a
  test-only layer), no failed units, 11.5-13.6 s in the VM (initrd 6.7-7.2 s: the forced amdgpu
  load, see `docs/todo.md`).
- Updates from a registry (`bootc switch`/`upgrade`), image split per package with
  [chunkah](https://github.com/coreos/chunkah) (128 layers, 1.2 GB, it reads the pacman database
  at `/usr/lib/sysimage`): a full rebuild with the same package versions changed 12 layers, 208 MiB
  downloaded, 7 s to stage, +91 MiB on disk (composefs stores each file once). arkdep downloads the
  whole image (~900 MB) every time. Of the 208 MiB: 118 MiB are the bootc binaries rebuilt from
  source (not reproducible; `install-all` also ships the integration tests), 62 MiB the initramfs
  (regenerated every build), ~28 MiB generated files (pacman db, caches, certificates).
- `/etc` 3-way merge: a local edit to an image file and a new local file survive updates; an image
  change to a file the machine did not touch is applied; when both changed a file, the local copy
  wins and the image change is silently dropped. No `migrate_files` list needed.
- `/var` (journal, `/var/home`) is shared by all deployments. `bootc rollback` works (two
  deployments, each with its own `/etc`).
- `pacman` fails on the read-only `/usr`, as with arkdep; `bootc usroverlay` gives a writable
  `/usr` until the next reboot (try packages without rebuilding).
- Rootless podman and distrobox work as `roger`.

## T480 rehearsal (VM, bootc 1.17.0 -> 1.17.1, 2026-10-08)

A VM with the T480's layout (ESP, swap, ext4 root, ext4 `/home` with the user's files) booted from
the installer ISO (`cow_spacesize=2G`), `bootc/install` downloaded from GitHub:

- Install in ~1 min (pull from the registry included). Boots in 7-8 s, no failed units; sudo, iwd,
  the `/home` partition at `/var/home`, swap (priority 10, after zram), the firmware boot entry.
- `bootc upgrade` to the next build staged it in 8 s (changed layers only). After the reboot the
  install-time kernel arguments (`/home` and swap mounts, `resume=`, `rootflags`) were still there,
  and the `/etc` 3-way merge applied the image's corrected modes (`/etc/systemd` 775 -> 755,
  libvirt's `default.xml` 644 -> 600). The previous image stays as the rollback entry.
- `bootc status` showed no `version` on composefs (1.17.0 and 1.17.1) although the image had the
  label: the composefs backend reads only the manifest annotation, which `bootc/build` now sets too
  (bootc-dev/bootc#2227, fixed in 1.17.3).
- The `userland` distrobox broke when its first setup was interrupted (see the dotfiles'
  pre-init hook): not bootc specific.

## Problems found

- bootcrew's Arch image failed to build every day from 2026-09-03 to 2026-12-06 (CI), until
  bootcrew/mono#48. Building bootc on Arch needs `--no-default-features` (the `selinux` feature
  links libselinux, only in the AUR).
- The recipe's `NoExtract usr/include/*` breaks compiling bootc: the builder stage uses plain Arch.
- podman bind mounts `/etc/resolv.conf` and `/etc/hostname` during builds: `--no-hostname`, and the
  overlay's `resolv.conf` link becomes a tmpfiles.d entry.
- `/usr/local` is a link to `/var/usrlocal`, which bootc never updates after the install: the
  scripts live in `/usr/bin` (the arkdep recipes have them in `/usr/local/bin`).
- Overlays extracted with `tar -xp` kept the checkout's UID 1000 and 775 modes, also on existing
  directories (`/usr`, `/etc/systemd`, `/etc/sudoers.d`): sudo ignored `sudoers.d` and iwd failed
  on D-Bus (the first registry image, `p14s:2026-10-07`). They are now extracted as root like
  arkdep-build's `cp -r`.
- bootc mounts the ESP read-only at `/boot`: `systemd-boot-random-seed.service` fails, masked.
- `bootc install` creates no firmware boot entry (only the `EFI/BOOT/BOOTX64.EFI` fallback):
  `install` adds or reorders it with `efibootmgr`. Reported: bootc-dev/bootc#2557 (`bootctl --root`
  skips EFI variables unless `--variables=yes`).
- No boot menu: `bootctl install` writes a `loader.conf` with every line commented out, so bootc's
  own `timeout 5` (only written when the file is missing) never landed. Reported:
  bootc-dev/bootc#2558. Since 1.17.4 bootc copies the image's
  `/usr/lib/bootc/install/systemd-boot/loader.conf` over it; ours is in the base layer, with the
  menu hidden since 2026-10-19 (`timeout 0`). Every entry was titled "Arch Linux": the titles come
  from the image's os-release.
- Before 1.17.3, `bootc status` showed no version on composefs for an image with only the
  `org.opencontainers.image.version` label: that backend read only the manifest annotation (the
  ostree one the label). `bootc/build` sets both; reported in bootc-dev/bootc#2227 (comment of
  2026-10-08).

## Missing before real use

- Done: the registry on the build server (`insecure` in `registries.conf.d`), retention
  (`prune`), `bootc` packaged once in `[aur]` instead of compiled in every build.
- Done (2026-10-08): image signing, sigstore (see the main README, Signatures).
- Machine-specific kernel arguments: `install` passes the `/home` mount, the swap partition and
  `resume=` with `--karg`, and they survive `bootc upgrade` (rehearsal). Hibernation works
  on the P14s (2026-12-14).
- `arkdep-diff`. Done: `notify-image`, the status page, updates (`bootc-update.timer`) and the
  waybar indicator. btrbk is not in the bootc images (2026-10-18): its `snapshot_dir
  /arkdep/snapshots` does not exist there and the T480's home is ext4; the backups of the homes to
  the server (`restic-backup`, 2026-12-11, [above](#backups)) replace its local snapshots of
  `~/.gnupg`.
- The root is ext4 with fs-verity since 2026-10-18 (the T480 reinstalled), a filesystem upstream's
  CI covers; btrfs, "expected to work but not tested", had worked here but hit a kernel fs-verity
  bug with compressed extents.
- Boot counting since 2026-10-19 (above): composefs bootc has none of its own
  (`bootc-boot-failure-detection(7)`: "likely to be added in the future"), so the base layer adds
  systemd-boot's counter to the entry of each update; arkdep's `p14s/update.sh` does the same with
  `+3`, but marks a boot good once `sysinit.target` is reached (no `check-no-failures`).
- No in-place migration from arkdep: `install` reinstalls the root partition and keeps a separate
  `/home` partition (the T480 layout); the P14s, with `/home` inside its btrfs root, was
  reinstalled whole and its home restored from its backup (2026-12-14).
