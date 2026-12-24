# bootc images (`bootc/`)

@README.md

- `build-bootc@<recipe>`: `bootc/build` (podman build `--pull=newer --no-cache --no-hostname`:
  `newer` keeps the local base image when Docker Hub does not answer, the build upgrades its
  packages anyway; package list to `/mnt/repo/bootc/<recipe>/candidate.packages`, compared with the
  newest `<recipe>-<date>.pkgs` for the 20 % check; chunkah rechunk into an OCI directory layout in
  `/var/tmp` (`-o oci:`, gzip layers), pushed as it is by skopeo (`copy --preserve-digests`),
  signed, then remove the local image; that part is `push_image` in `lib/push-image.sh`, shared with
  the userland image), then `bootc/test` (below). On a pass `tag_image` (same file) points `<date>`
  and `latest` at the candidate: its manifest copied byte for byte through the registry API, so the
  digest and the signature are the candidate's. The list becomes `<recipe>-<date>.pkgs`, then
  `bootc/prune` and `image/notify-image` with `REPO_PATH=/mnt/repo/bootc/<recipe> KIND=bootc`.
- The retry does not hold the lock while it waits: `Restart=on-failure`, `RestartMode=direct` (no
  `OnFailure=` for the first failure), `RestartPreventExitStatus=99`, and `lib/retry-once` exits
  99 when `NRestarts` is already 1, so `notify-failure@` reports only the retry's failure.
  `NRestarts` is reset by every start (timer, status page, by hand). The retry runs the `git pull`
  again.
- `bootc/test [--from <previous> | --fallback <other>] <image>` (since 2026-10-18, the update
  test too; the fallback since 2026-10-19):
  `podman pull --signature-policy` with the base layer's `policy.json` pointed at
  `keys/distro-builder-sigstore.pub` (a missing signature or blob fails here),
  `bootc install to-disk --via-loopback --generic-image` (no firmware boot entry on the build
  server) onto a sparse 20 GB raw file in `/var/tmp`, ext4 like `bootc/install`, with
  `console=ttyS0 systemd.journald.forward_to_console=1`,
  `systemd.mount-extra=LABEL=EFI-SYSTEM:/boot:vfat:ro` and `--root-ssh-authorized-keys` (a
  throwaway key), then QEMU (KVM, q35, Debian's OVMF 4M, user networking with SSH forwarded to
  `127.0.0.1:$SSH_PORT`, 10022). A boot passes when root's SSH answers with a new boot ID and
  `systemctl is-system-running --wait` says `running`, and no line of the serial log matches
  `FAILURE` (also during the shutdown of an update), within `BOOT_TIMEOUT`; the end of the boot
  comes from SSH, not "Startup finished" on the console, whose getty writes terminal resets into
  the middle of the journal's lines (`iso/test-install` saw one cut). On failure the matching
  lines and the tail go to the journal and so to the notification.
  - The ESP karg: the ESP read-only at `/boot` (with systemd's `fmask=0022`), as bootc writes it
    for an install onto partitions (`bootc/install`: `systemd.mount-extra=UUID=<ESP>:/boot:auto:ro`).
    `to-disk`'s own layout writes none and leaves the ESP to systemd-gpt-auto-generator: an
    automount, read-write and `umask=0077`, under which the first fallback runs passed without
    exercising the read-only remounts of `bootc-boot-count` and `systemd-bless-boot` (a bless that
    failed on the T480's read-only ESP would make every good update fall back after three boots).
    The test fails when `/boot` is not mounted `ro` after the first boot. The waybar indicator,
    which reads the entries as the user, runs as `nobody` in the fallback test. Also
    `systemd.mask=flatpak-preinstall.timer`: the update and fallback VMs live past its 2 minutes,
    and each test would download the image's Flatpak apps from Flathub. The timer, not the
    service: a timer whose unit is masked fails to start, a failed boot (first try, 2026-11-30).
  - `bootc/build` runs it twice: the candidate installed new with `--fallback
    <repository>:latest`: installed with `--target-imgref` latest (what an install follows), so
    the VM's own `bootc-update` stages latest as the clients' timer does; the staged entry gets
    `systemd.unit=reboot.target` (edited in `entries.staged` in a mount namespace of its own,
    found by the `depl_id` like `bootc-boot-count`), and after the reboot the candidate's
    `bootc-boot-count` counts it, three boots reboot at once (no SSH: `boot` just waits for a new
    boot ID), and the fourth must be the candidate again: its digest booted, latest's entry
    `+0-3`, `bootc-update` reporting "No update staged" (bootc upgrade skips the rollback) and
    "Did not boot", the indicator's class `failed` (when the image has the wlroots-session module).
    Then `--from <repository>:latest`:
    the current latest installed and booted, given a machine's state over SSH (`useradd`, the
    hostname, a line appended to `/etc/issue`, `fw allow 12345`, a file in `/var/lib`), `bootc
    switch` to the candidate inside the VM (the clients' pull: composefs, the signature, chunkah's
    layers), `systemctl reboot` in the same QEMU, then: booted digest = the candidate's manifest in
    the registry, rollback = latest, two boot entries, the local state kept, and, when latest has
    `bootc-boot-count` (the finalization at the shutdown is latest's), the update counted and
    marked good (`systemd-bless-boot.service` active, no counter left in the entry names). A
    host's first image (no latest) gets only the install. `--from` and `--fallback` need signed
    images: the VM's own policy checks.
  - A unit that fails only in a VM gets an exception in `FAILURE`, never removed from the image.
    Besides KVM, QEMU and OVMF (the main README, build server) it needs ssh and python3. Serial
    log lines that are no unit failures and do not fail it: systemd-resolved "Failed to
    open /etc/resolv.conf: Permission denied" (a fresh install only, before tmpfiles links it),
    and, on the T480 too, `systemd-tmpfiles` "fchmod() of / failed: Read-only file system" and
    `set-wireless-regdom` exiting 1. Its EXIT trap runs with `set +e`: with `set -e` the second
    `podman rmi` of an image already removed made a passed test exit 1. The zram device reset at
    the shutdown (`systemd-zram-setup@.service`'s `ExecStop=`) once failed with "Device or resource
    busy" right after the swap on it went off, a failed unit in the shutdown of an update: the base
    layer ignores that failure (drop-in `reset.conf`), harmless at a shutdown.
  - The SSH login as root starts root's user manager: `deploy-userland` (a user unit enabled
    for every user) has `ConditionUser=!@system` since then, or it would clone the dotfiles and
    pull the userland image for root, and the login would wait for it. The user managers' lines
    (`systemd[<pid>]` other than 1, `USER_MANAGER`) do not count as failures: in root's,
    pipewire's `ConditionUser=!root` left wireplumber and filter-chain with "Dependency failed"
    (the first two test builds, 2026-10-18). No user manager runs for root on a real machine.
- The shared lock (`/run/build-image.lock`, taken through `lib/build-lock`) is there for memory,
  and because the registry's `garbage-collect` must never run during a push (it deletes blobs of
  unfinished uploads). prune
  deletes manifests through the API (`REGISTRY_STORAGE_DELETE_ENABLED`), runs
  `registry garbage-collect --delete-untagged` in the `distro-registry` container and then restarts
  it: registry:2 caches blob descriptors in memory, and without the restart a later push skipped
  uploading a blob the collection had deleted (a broken image, seen in a test). That restart is why
  `build-bootc@` has `Wants=distro-registry.service`, not `Requires=` (a restart of a required unit
  stops the requiring one, prune included).
- `bootc` from `[aur]` is signed: the build trusts `keys/distro-builder.asc` and adds `[aur]` only
  for that `pacman -S` (the `selinux` feature, left out, links libselinux).
- chunkah (`quay.io/coreos/chunkah`) and skopeo (`quay.io/skopeo/stable`) run as containers pinned
  to a version (`lib/push-image.sh`): chunkah's gzip output is byte-identical for identical input
  (two runs, 2026-10-09), so unchanged layers keep their digests and clients skip them; a new
  chunkah could change every digest and make every client download the whole image (~1 GiB). Bump
  the pin on purpose.
  The push went from `podman load` + `podman push` (an uncompressed import of ~3.5 GB, then
  recompression) to skopeo on 2026-10-09: the first image pushed that way uploads, and clients
  download, every layer once (podman's gzip bytes differ from chunkah's).
- The CachyOS key is `keys/cachyos.asc` (exported from `cachyos-keyring` 20240331, fingerprint
  `882DCFE48E2051D48E2562ABF3B607488DB35A47`, the same key keyserver.ubuntu.com serves) and
  `cachyos-keyring` comes from `[cachyos]`: until 2026-10-18 each build fetched the key from the
  keyserver and the keyring from a fixed URL, two outside services that could fail the build. The
  arkdep recipe (`common/extensions/pre_build.sh`) and the userland image still do.
- `push_image` labels the image `org.opencontainers.image.revision` with the checkout's commit
  (`git describe --always --dirty --abbrev=40`; `safe.directory` because root runs git in admin's
  checkout; `unknown` in a copy without `.git`): which change built an image that misbehaves.
- `layers/` (until 2026-10-18 `build-recipe.sh` replayed the arkdep recipes and undid what bootc
  does not want): a host's `layers.list` must start with `base` (`ci/check` checks the names); it
  may name another host's directory (a variant of that machine, `t480-kde`), never its own.
  `apply-layers` applies each layer, then the host directory: `pacman -S --needed` of its
  `packages.list` (one transaction per layer: `linux-cachyos` and `dracut` must stay in the same
  one, dracut provides the kernel's initramfs dependency), then its `overlay/` (below). Then the
  sigstore key from `keys/`, `preset-all` (system and `--global`), `locale-gen`, the icon caches
  (`gtk-update-icon-cache` of every theme that has one: an overlay's icon is missing from the
  cache the packages' hook made), `pacman -Scc`.
  The build argument and the unit instance keep the name `RECIPE` (`build-bootc@<host>`, the
  registry repository). A file that a later layer's package also ships must not be in an earlier
  layer's overlay (pacman: "exists in filesystem"). The bootc adjustments made in the files copied
  from the arkdep recipes, besides those of the README's problems found (`/usr/bin`, the
  `resolv.conf` link): the references to the scripts, `nsswitch.conf` without `altfiles`, the
  kernel arguments of the arkdep boot template as `usr/lib/bootc/kargs.d/10-base.toml`, no btrbk.
  Checked on 2026-10-18 against `build-recipe.sh`'s
  t480 image of the same commit, both built back to back (rootless podman on the P14s): the same
  packages and versions (btrbk aside), the same files, modes, owners and enabled units, the same
  initramfs byte for byte. Contents differed only in two comments of `sudoers` and `pam_env.conf`
  (`build-recipe.sh`'s `/usr/local/bin` sed ran over package files too), in files generated anew by
  every build (`/etc/nvme/hostid`, `hostnqn`, `java-cacerts.jks`, the `-` backups of the account
  files) and in dynamic system IDs: `systemd-sysusers` numbers new users and groups in transaction
  order (one transaction per layer now), so `libvirt`, `qemu`, `dnsmasq`, `fwupd`, `git`, `seat`...
  got other numbers. No image file is owned by them, and an installed system keeps its own
  `/etc/passwd` and `/etc/group` (changed locally by the install, so bootc's merge keeps the local
  copy and sysusers adds new accounts at boot): only a new install sees the new numbers.
- Presets: first match wins; `base/.../81-base.preset` ends with `disable *` (also what systemd's
  `90-systemd.preset` would enable), every other layer has its own `80-<layer>.preset`, which
  sorts before it. Units bootc systems need in the base layer: `@{HOMEDIRS}+=/var/home/` for
  AppArmor (`/home` links to `/var/home`), `bootc-update`, the masked random seed unit, the
  `systemd-boot-update.service` drop-in (below). The registry's client config (`/etc/containers`)
  is the same in the arkdep recipes' generic overlay because the arkdep images pull the userland
  image from the registry too. The key: `apply-layers` here, `common/extensions/post_install.sh`
  for arkdep (`image/build` mounts `keys/`).
- Signing (sigstore, since 2026-10-08): `bootc/build` pushes the candidate with
  `--sign-by-sigstore-private-key /etc/distro-builder/sigstore/distro-builder.private
  --sign-passphrase-file .../passphrase`. `ALLOW_UNSIGNED=1` for local test runs; until 2026-10-18
  a push without the key went unsigned with a warning, and every client would have refused the
  image and stopped updating without a word. The push goes to `<server>:5000`, not localhost: the
  signature names the reference it was pushed as, and the clients' policy uses `matchRepository`.
  skopeo (like podman) only writes sigstore attachments with `use-sigstore-attachments` in
  registries.d: the server gets the base layer's `registries.d/50-distro-builder.yaml` from
  `install`, and `lib/push-image.sh` mounts `/etc/containers/registries.d` into the skopeo
  container. The clients' `policy.json` keeps Arch's default (accept anything) for every other
  registry, so distrobox and dev container images are unaffected. composefs bootc pulls through
  skopeo's image proxy with the default config, which applies `/etc/containers/policy.json`
  (`bootc_composefs/repo.rs`). Until 2026-10-09 an image replaced by a second build of the same
  day stayed, untagged, with its signature (~1 GiB each: the garbage collection only ran when a
  dated tag was deleted); deleting such a signature triggers the collection, which removes the
  untagged image. `candidate` is not a date: prune keeps it; after a failed boot test it names the
  failed image until the next build moves it, and then prune deletes that image's signature and
  the collection the image.
- `bootc-update` (run by `bootc-update.timer`, base layer, enabled by `81-base.preset`):
  `bootc upgrade` (stage only) and `/run/bootc-update/staged` (recipe, version, package list URL)
  for the indicators and the notifications (workstation module). The version is the date tag,
  `org.opencontainers.image.version` (label and manifest annotation: README, problems found).
  `bootc-fetch-apply-updates.timer` stays disabled: it reboots by itself and only runs on ostree
  boots (`/run/ostree-booted`).
- `arkdep-update-status` (wlroots-session module) tells the two apart by `/arkdep/config`: arkdep
  when it exists, bootc otherwise.
- Boot counting (since 2026-10-19; composefs bootc sets up none, `bootc-boot-failure-detection(7)`:
  "likely to be added in the future"; bootc's ostree backend leaves it to greenboot):
  - `bootc-boot-count` (base layer) is an extra `ExecStop=` of `bootc-finalize-staged.service`
    (drop-in `boot-count.conf`): ExecStop lines run in order, the next only after a success, so it
    runs once bootc has swapped `entries.staged` into `entries` at the shutdown. It finds the
    staged deployment's entry by the `depl_id` of `/run/composefs/staged-deployment` in its
    `composefs.digest=` option (the kernel directory can be an older deployment's, reused when
    kernel and initramfs are the same) and renames it `<name>+3.conf`, the ESP remounted
    read-write in the unit's mount namespace. Not at staging time (`bootc-update`): `bootc switch`
    or `bootc upgrade` by hand would miss it, and bootc writes `entries.staged` anew at each
    staging, without counters (primary `-1.conf` with sort-key `bootc-<os>-0`, the booted one
    `-0.conf` with `-1`). bootc reads the entries by contents (any `*.conf`), so the counter in
    the name does not disturb it. `bootc rollback` writes its entries at once (no finalization):
    not counted, it goes to an image that has booted.
  - `systemd-bless-boot.service`, added by its generator only on a boot systemd-boot counted
    (`LoaderBootCountPath`), drops the counter after `boot-complete.target`, which
    `systemd-boot-check-no-failures.service` (`81-base.preset`) makes wait for `default.target`
    without a failed unit. Without that unit `boot-complete.target` only needs `sysinit.target`:
    arkdep's `+3` entries on the P14s are marked good 12 s into the boot. The bless unit gets the
    same read-write remount drop-in as `systemd-boot-update`, in the same process as the command
    (below).
  - After three failed boots the entry is `+0-3` and sorts last. bootc then takes the booted
    deployment for a queued rollback (it sorts by sort-key only, and the default entry is not the
    booted one), and `bootc upgrade` skips an image that is already a deployment (`validate_update`
    in `bootc_composefs/update.rs`: "matching a non-booted deployment (staged/rollback) means
    skip"): that is why the failed image is not staged again until `latest` moves on. `bootc
    switch` to it fails ("same fs-verity digest"). The report: `bootc-update` prints "Did not
    boot: <title>", the indicator gets the class `failed`. `sudo bootc rollback` would make it the
    default again (bootc asserts exactly two entries).
  - No `panic=` on the command line: a kernel panic hangs. An unattended machine with automatic
    reboots (the thin client of `docs/layers.md`) wants `panic=`. The first update to an image
    with counting is finalized by the image before it: not counted.
- `apply-layers` puts the `SERVER` build argument in place of `@SERVER@` in the staged overlay
  files (`grep -rlZF | xargs sed -i`, which keeps their mode), and refuses to run without it.
- `apply-layers` copies the overlays like arkdep-build's `cp -r`: `tar --no-same-owner
  --no-same-permissions` into a staging directory, then `cp -r` to `/` (existing files and
  directories keep owner and mode; plain `tar -xp`: README, problems found). `COPY` gave existing
  dirs the checkout's 775 (server umask 0002), and tar replaced existing files with the overlay's
  mode (libvirt's 600 `default.xml` became 644). The Containerfile fails the build when
  `pacman -Qkk` reports an owner or mode mismatch (expected: `/proc`, `/sys`, `utempter`) or a file
  belongs to UID 1000; at runtime `/var/...` entries also differ (created by tmpfiles). The base
  layer's `/etc/tmpfiles.d/systemd-resolve.conf` (the `resolv.conf` link) replaces systemd's file
  of that name (its only line is the stub-resolv.conf link; two entries for the path logged
  "Duplicate line" at every boot).
- The read-only ESP (`systemd.mount-extra=...:/boot:auto:ro`; systemd-boot refreshes the random
  seed, so its unit is masked): `systemd-boot-update.service` (enabled since 2026-10-18: nothing
  else updates systemd-boot on the ESP) gets a drop-in that remounts `/boot` read-write in the
  unit's own mount namespace (`PrivateMounts=yes`), as bootc does to write the entries
  (`mount_esp_writable` in `bootc_composefs/boot.rs`): the remount changes the superblock, but the
  system's mount keeps its own read-only flag. Without it `bootctl update` fails as soon as the
  image has a newer systemd-boot than the ESP (the boot test cannot see it: it installs the image's
  own). The remount runs in the same process as the command (`ExecStart=` replaced by `sh -c
  'mount -o remount,rw /boot; exec <upstream command>'`): a remount in `ExecStartPre=`, the first
  version of this drop-in and of `systemd-bless-boot`'s, does not reach `ExecStart=`, which still
  found `/boot` read-only (`systemd-bless-boot`: "Read-only file system", bootc/test with the ESP
  read-only, 2026-10-19). Keep the replaced command in line with upstream's unit.
  `fwupd.service` has one too (2026-12-15): its own sandbox (`ProtectSystem=full`,
  `ReadWritePaths=-/boot/EFI`) gives `/boot/EFI` the system mount's mode, so the capsule updates
  (BIOS, EC, ME) failed with "Read-only file system" on the T480. A remount of the system's `/boot`
  after fwupd has started does not reach its namespace (a restart of fwupd would). Its drop-in
  remounts the submount `/boot/EFI`, not `/boot`, and adds `@mount` to its `SystemCallFilter=`.
  `bootc/test` checks it on `<image>`: with `--from`, after the update. Checked at the first boot,
  the old `latest` of the update test lacked the drop-in, and the first builds with the check
  failed (2026-12-15).
- `network-online.target`: `systemd-networkd-wait-online` runs with `--any` (drop-in in the base
  layer, and in the arkdep recipes' generic overlay): by default it waits for every managed link,
  and an Ethernet port without a cable (or `wg0`) stays "configuring", a 2 min timeout and a failed
  unit (the T480's `degraded`, 2026-10-17). `archlinux-keyring-wkd-sync.timer` (enabled by
  archlinux-keyring with a link in `/usr/lib`, out of reach of the presets) is masked in the base
  layer: it was the only unit pulling in `network-online.target` there, and its weekly refresh
  changed `/etc/pacman.d/gnupg`, which bootc's `/etc` merge then keeps as a local change, so the
  keyrings of later images would not reach it. pacman is not used on a bootc host.
- DHCP: `ClientIdentifier=mac` in `80-wifi.network` and `89-ethernet.network` (2026-10-18; the
  arkdep recipes too). networkd's default client identifier is a DUID made from the machine-id,
  which is new with every install (the T480 changed address) and, on arkdep, with every
  deployment (`/etc/machine-id` is not migrated: the P14s changed address with each image). The
  addresses stay dynamic: the same one comes back while the DHCP server remembers the lease.
- `bootc/install`: the root is `mkfs.ext4 -O verity` like bootc's own `to-disk` (btrfs before
  2026-10-18), mounted `noatime` (`rootflags=noatime`). podman's storage cannot sit on the live
  overlayfs root: on a whole disk it borrows the new home partition (`.bootc-install`, removed
  afterwards, so the install needs no RAM for the image), keeping a home a tmpfs (~5 GB of RAM).
  `TMPDIR` and `/var/tmp` (bind mount) go there too: the live overlay has 256 MiB without
  `cow_spacesize=`, and `bootc install` mounts the host's `/var/tmp` into its container for its
  temporary files (`ensure_mirrored_host_mount`); the T480's first install filled it ("no space
  left on device" pulling into the composefs repository, 2026-10-18), which `iso/test-install` had
  not seen because it booted the ISO with `cow_spacesize=2G` (now only for an ISO without podman).
  The ISO brings podman, the base layer's registry config, its `policy.json` as
  `/etc/containers/distro-builder-policy.json` (the pull uses it with `--signature-policy`; the
  live system's own belongs to containers-common) and the sigstore key; on another live system the
  installer installs podman and writes the same files (the key from GitHub). `wipefs` +
  `mount -t ext4` (udev's cached probe may still say the old filesystem), the target at `/target`
  in the container (`/mnt` links to `var/mnt` in a bootc image), user/hostname/Wi-Fi written to
  `/state/deploy/<id>/etc` and `/state/os/default/var` (`useradd --prefix`), and an `efibootmgr`
  entry. It deletes the ESP's `bootc_*.conf` entries (and `EFI/Linux/bootc_composefs-*`) whose
  root is the reformatted partition or gone: they share title and sort key with the new one and
  the version is a hash, so systemd-boot booted a stale one in a rehearsal.
- `loader.conf` is in the base layer (`usr/lib/bootc/install/systemd-boot/`): the menu hidden
  (`timeout 0`, since 2026-10-19: boot counting falls back without it) and the arkdep installer's
  other lines. bootc (1.17.4 on) copies it to the ESP after `bootctl install`, at the install only:
  a change there reaches installed machines only by hand (`README.md`, boot menu).
- `fs-verity ... FILE CORRUPTED!` in the T480's kernel log (kernel 7.2.9-1-cachyos) was the btrfs
  bug with compressed extents (the root was mounted `compress=zstd:1` by `bootc/install` until
  2026-10-18), not damaged data: the reads succeed on retry. Details, reproducer and options in
  `docs/todo.md`. Gone with the ext4 root; `bootc/test` counts it as a failure again.
- Boot entry titles: bootc uses `PRETTY_NAME` and `VERSION_ID` of the image's `/usr/lib/os-release`;
  the Containerfile sets them to `Arch Linux (<recipe> <tag>)` and `<tag>.<HHMM>` (`VERSION` and
  `VERSION_ID` build args from `bootc/build`; systemd-boot appends the version to equal titles, two
  builds of a day), and links `/etc/os-release` to it (the Arch container image ships its own
  copy) before dracut runs: dracut writes `initrd-release` from `/etc/os-release`, and the
  copy's `VERSION_ID` (the Arch image's build, e.g. `20261011.0.609834`) made a new initramfs
  with every new Arch image until 2026-10-18 (the T480's 2026-10-11 and 2026-10-16 images: the
  same `vmlinuz`, initramfs differing in `initrd-release`, `libzstd` and plymouth's `libfreetype`).
  The initramfs must stay byte for byte the same when its contents do: bootc's soft reboot
  requires the same boot digest (sha256 of `vmlinuz` + initramfs) and kernel command line.

## What the layers hold: notes and pitfalls

The arkdep recipes have the same files (`image/arkdep-build.d/depends/generic` and `depends/sway`,
the scripts in `/usr/local/bin` there), and a copy of `restic-backup` as of 2026-12-11. No machine
runs them since 2026-12-14: fixes go only here, and those copies go with the recipes
(`docs/todo.md`).

Base layer (`layers/base`):

- **`locale.conf`** is read by systemd as an environment file (PID 1, `systemd-localed`, the user
  managers): plain `KEY=value` lines. With `export` in front (copied from the arkdep recipe) no
  line was an assignment: `LANG` fell back to `C.UTF-8` and `localectl` showed no locale, Plasma
  and SDDM in English (2026-11-30; on sway the shell's own `LANG` hid it). `bootc/test` checks
  `localectl` on the image under test, in the update test after the switch: the first build with
  the check ran it on the first boot, the old `latest` (still with `export`), and failed
  (2026-12-01). The locales themselves were missing too: every image had only `en_US`, because the
  Arch image installs glibc without its locale sources (its own `NoExtract`) and `-Syu` keeps that
  copy while it is current, so `locale-gen` found no `ca_ES` or `es_ES`, said so in the build log
  and exited 0. The Containerfile installs glibc again (as `userland/Containerfile` does), and
  `apply-layers` fails when a locale of `locale.gen` is not in `locale -a`.
- **NoExtract and hardlinks**: pacman cannot create a hardlink whose target was excluded. This broke
  `glibc-locales` (shared `LC_*` files). Locales are now generated with `locale-gen` from
  the overlay's `etc/locale.gen`; do not reintroduce `glibc-locales`.
  When adding a NoExtract rule, check the package for hardlinks (`bsdtar -tvf` shows `link to`).
- **NoExtract rules** live in `pacman.conf` (last matching pattern wins). They drop docs, non
  ca/es/en translations, headers (no compiler on host), unused JetBrains Mono Nerd variants and
  Intel platform firmware not used by any device. `i915` firmware must stay (T480).
- **Mirrors**: a single stalled mirror fails the whole transaction ("Operation too slow"); keep
  several servers in `mirrorlist`.
- **dracut modules left out** (`dracut.conf.d/20-omit-unused.conf`): no LUKS (`crypt`,
  `systemd-cryptsetup`, `dm`, `fido2`, `pkcs11`), RAID, LVM, TPM measurements or `hwdb` in the
  initramfs, and of fsck only ext4's (the root; the arkdep recipes, with a btrfs root, have none).
  Encrypting a disk or using RAID, LVM or TPM-bound secrets needs their modules back there first, or
  the system will not find its root.
- **Initramfs size**: 46-47 MB until the image `2026-11-15`, 82 MB since `2026-11-22`, with no
  change of ours. dracut 111 under a newer glibc installed nothing from the kernel module
  directories its modules take whole (`instmods =<directory>`: its fts walk with `FTS_NOSTAT`,
  fixed by dracut-ng 40e7af01 in dracut 112), so those images had a smaller initramfs by accident
  and booted all the same. dracut 112 brought the generic set back: about 950 more modules (DRM
  10 MiB, SCSI 5 MiB, filesystems, HID). Each image's kernel and initramfs take 60-95 MB of the
  ESP (the T480's: 960 MB).
- **Memory tuning** is a hand-picked subset of `cachyos-settings` (the package itself is not
  installed: it pulls `ananicy-cpp` and gaming/NVIDIA tweaks): `sysctl.d/99-optimizations.conf`,
  zram as big as RAM, `udev/rules.d/30-zram.rules` (zswap off once zram is up) and
  `tmpfiles.d/thp.conf`. Compare with the current package (`pacman -Sp cachyos-settings`) when
  revisiting it. Its `systemd-oomd` slice defaults are left out on purpose: oomd kills whole leaf
  cgroups, and the `userland` distrobox is a single podman scope holding Brave, VS Code and the
  terminals, so it would be the likely victim when dev containers exhaust memory.
- **Journal**: capped with `SystemMaxUse=1G` in `journald.conf.d/50-size.conf` (the default would be
  4 GiB). bootc shares `/var/log/journal` between deployments; arkdep keeps one per deployment.
- **Lid and suspend** (`etc/systemd/logind.conf`): the lid suspends only on battery
  (`HandleLidSwitchExternalPower=ignore`): logind counts as docked only while an external display is
  connected, so turning off the P14s' monitors on the dock (lid closed) suspended it.
  `IdleAction=ignore`: logind's idle suspend (it was `suspend` after 15 min) never saw a sway
  session as idle (no idle hint) but did act with no session at all, at the login prompt or over SSH
  (the T480 on its charger, reached by SSH, suspended). swayidle locks after 10 min and, on battery
  only (`systemd-ac-power || systemctl suspend`), suspends after 15 min.
- **Firewall** (`etc/nftables.conf`, `usr/bin/fw`): `fw` used to add elements to sets the ruleset
  did not define, ignore the failure and then dump `nft list ruleset` over `/etc/nftables.conf`
  (libvirt tables and counters included, `destroy table` gone): the port stayed closed and the file
  no longer matched the image (2026-10-13). Now the sets live in `nftables.conf`, which includes
  `fw.nft` with a wildcard (a missing directory is no error), `fw` only rewrites that file, and it
  restores the previous one when `nft -c` fails. The sets have `flags interval`: a port inside an
  open range is a conflict that `nft -c` catches; without that check the whole ruleset, and so the
  firewall, would fail to load at boot. Test changes without root in a network namespace: `unshare
  -rn nft -f <copy of nftables.conf>`.
- **Registry client**: the base layer's `policy.json` overrides `containers-common`'s. A
  `~/.config/containers/policy.json` would take precedence for rootless podman (none on the
  laptops, 2026-10-09).
- **AppArmor in containers** (`etc/apparmor.d/local/curl`): AppArmor 5 (5.0.2, 2026-12) ships
  enforcing profiles for common commands, and the kernel attaches them by path inside containers
  too. The `curl` profile lets curl write only under home and `/tmp`, so devcontainer builds
  failed where root downloads into system directories (2026-12-15: a Dockerfile's PostgreSQL key in
  `/usr/share`, nvm in the `node` feature under `/usr/local`), with `curl: (23)` and "Failed to
  open the file ... Permission denied". The local rules let the file's owner write under
  `/usr/local` and `/usr/share`: on the host `/usr` is read-only and `/usr/local` resolves to
  `/var/usrlocal`, so they open only the containers' directories. Do not disable the profile:
  outside containers it still keeps curl out of `~/.ssh`, `~/.gnupg` and `~/.aws` and off the
  rest of the system. The package's other profiles for common commands (`tar`, `hostname`,
  `locale`, `lsblk`...) have caused no trouble so far (`tar`'s writes anywhere). Test without
  root: `curl -o <path> file:///etc/os-release` in a rootless container (a renamed copy of curl
  escapes the profile, which tells it from other causes); compile a changed profile from a copy of
  `/etc/apparmor.d` with `apparmor_parser -Q -K -b <copy> <copy>/curl`, and try it before an image
  with `sudo apparmor_parser -r -b <copy> <copy>/curl` (until the next boot).
- **Editor** (since 2026-12-18; vim before, which the `vi` package, ex-vi-compat, pulled in):
  neovim, and `/usr/bin/vi` is a link to `nvim` in the overlay. What finds no `EDITOR` falls back
  to vi: `visudo`, `systemctl edit` under sudo (which resets the environment; systemd tries
  `editor`, `nano`, `vim`, `vi`), git, crontab. No package of an image may provide `vi`
  (ex-vi-compat would collide with the link). vim's `xxd` went with it (nothing here used it).

Laptop module and hosts:

- **TLP precedence**: `/etc/tlp.conf` is read after `/etc/tlp.d/*.conf` and overrides it, so the
  laptop module's `tlp.conf` must not set host specific options (the host's `tlp.d/50-<host>.conf`).
  `CPU_SCALING_*_FREQ` values are in kHz.
- **Boot splash** (`themes/arch-pearls`, Plymouth's `script` module; its images come from
  `splash/gen`, beside the overlay so that they stay out of the image). In the script language a
  variable first assigned inside a function is local to it, and a function that does not exist (there
  is no `Math.Pow`) gives no error, only an empty value: the theme just looks wrong. A sprite that
  changes redraws its whole area, so the two halos, as wide as the screen, change 2.5 times a second
  and the small images 25: with the halos breathing too it took 55 % of a core instead of 36 %.
  `themes/arch-spinner` takes its images from `themes/spinner` (the plymouth package's, with the
  overlay's `watermark.png`), and `splash/gen` the logo's shape.
  The X11 window of `splash/preview` is one monitor only. For the real renderer, an initramfs made by
  the host's `dracut` (`--no-hostonly`, `virtio_gpu`) in a bwrap with the overlay's themes over
  `/usr/share/plymouth/themes`, booted in QEMU with a root that does not exist: `-device
  virtio-vga,id=gpu0,max_outputs=2`, `video=Virtual-2:2560x1440e` (the second output is disconnected
  otherwise), `plymouth.ignore-serial-consoles`, and `screendump <file> gpu0 <head>` in the monitor.
  There, with two 2560x1440 screens (2026-12-14), the whole VM took 53 % of a core with
  `arch-pearls` and 20 % with `arch-spinner`; the initramfs is 3 MB bigger.
- **Firmware**: never use the `linux-firmware` meta package; pick split packages per host. To find
  what a machine needs: `modinfo -F firmware` over `lsmod` and map files to packages with `pacman
  -Ql linux-firmware-*`.

Workstation module:

- **Userland boxes** (`userland-update`, `deploy-userland`): the boxes come from the userland image
  (`userland/`). `userland-update` pulls it, reads the manifest it carries
  (`/usr/share/userland/distrobox.ini`), pins its `image=` lines to the digest it pulled and runs
  `distrobox assemble create --replace --name userland`; it asks before replacing a running box
  (its apps close) unless `--yes`, copies the image's D-Bus services to
  `~/.local/share/dbus-1/services` (plain files: the dotfiles' former links there are replaced, not
  written through) and removes the previous image. It also removes the services there that start
  something in userland (`Exec=/usr/bin/distrobox enter userland ...`) and the image no longer
  ships, and syncs them on every run, not only when it replaces the box: gvfs moved to the host
  images (wlroots-session module, below), and a box updated before the host image kept the old
  `org.gtk.vfs.Daemon.service`, which wins over the host's (`$XDG_DATA_HOME` comes first). Once
  userland is replaced it runs `userland-update-status refresh` (wlroots-session, if present),
  so the waybar notice goes whether the update ran from the module's click or from a terminal (it
  stayed until the hourly check when only the click refreshed it, 2026-10-16). `--dry-run` shows
  what would change; an older tag as argument goes back to it. `playground` keeps its image and its experiments until
  `userland-update --playground`, which moves it to userland's image and reinstalls the packages
  added in it (`pacman -Qqe` of the box minus `pacman -Qq` of the image, then `pacman -Syu
  --needed`). The lock is `flock -o` on a re-exec: a lock descriptor inherited by the boxes'
  conmon (distrobox starts them) stayed held for as long as the box ran (first version). It
  unsets `INVOCATION_ID`: with it set, podman leaves the conmon of a container it starts in the
  caller's systemd unit (it takes the unit for the container's manager), so a box started from a
  unit stopped with it. Updated from the waybar icon, userland stopped when waybar was restarted
  (2026-11-09); the click also opens the terminal in a scope of its own (`systemd-run --user
  --scope`, `userland-update-status`), or that restart would kill the update. Brave and VS Code
  outlived the stop (distrobox's `--pid host`), but the next `podman start` of the box killed the
  exec sessions left from its previous run, and those apps with them.
  `deploy-userland` (when the user manager starts: the first session after boot, SSH too) only
  runs it when there is no `userland` box: updates are the user's call. Before the image, the box
  was assembled from the dotfiles' `default.ini` and installed hundreds of packages on its first
  start; a session that ended meanwhile left it half set up (bootc T480 rehearsal, 2026-10-08),
  which a box from the image (nothing to install, `/.containersetupdone` in it) cannot be.
- **Per user** (since 2026-12-01): until then `deploy-userland` cloned `vonbloom/dotfiles` and
  created the boxes for every user of an image. Now the image names no one: `bootc/install
  --dotfiles` clones the dotfiles and leaves `~/.local/state/deploy-userland/dotfiles-pending`,
  and `deploy-dotfiles.service` (`deploy-userland --dotfiles`) runs their `./install` and removes
  the mark; the boxes (`deploy-userland.service`, after it) need `~/.config/userland.conf`
  (`IMAGE=`), which `userland-update` also reads for its default image. Cloned at install time:
  the first boot of a KDE image has no network until Wi-Fi is joined in the applet
  (NetworkManager does not read iwd's networks). The login does not wait for either unit: a user
  manager reports ready at `basic.target` (`manager_send_ready_on_basic_target` in systemd), and
  `default.target` comes later, in parallel with the session. So the KDE layer orders
  `plasma-plasmashell.service` after `deploy-dotfiles` (a drop-in): a look-and-feel the dotfiles
  set is there when the shell creates the first desktop. KWin starts before any unit of the
  session (`startplasma-wayland` runs it): dotfiles that change `kwinrc` must ask it to
  reconfigure. Not before `basic.target` instead: the hooks of `vonbloom/dotfiles` run
  `systemctl --user enable --now` (whose start job would wait for `basic.target`, a deadlock) and
  `gsettings` (D-Bus). In `userland-update` (`set -euo pipefail`) the file is read only when it
  exists: a `sed` of a missing file in a pipeline ended the script with no message.
- **`/etc/fonts/local.conf`** is this module's (the sway layer's until 2026-12-01): the userland
  image's manifest bind-mounts it into the boxes, and crun refuses to start a box whose bind
  source is missing ("cannot stat `/etc/fonts/local.conf`", the first `t480-kde` image).
- **Podman storage** (`podman-cleanup.timer`, user, monthly; in the sway layer until 2026-11-30):
  removes images unused by any container for 30 days and old VS Code server versions in the dev
  containers' shared `vscode` volume (VS Code adds one per update and never removes them: 10
  versions, 6 GB in 2026-10), and all but the highest version of each extension download in its
  `extensionsCache` (`sort -V`, `.sigzip` signatures go with their package; an age limit kept nearly
  everything: some extensions publish daily, 8 GB in a month). It never removes containers or
  volumes. After a VS Code update, windows of several dev containers restored at once race to
  install the new server into that shared volume: the losers fail (`mv -n ...` then `rmdir: ...
  Directory not empty`), "Reload Window" fixes them (the server is installed by then). Accepted
  (2026-10-08): `dev.containers.cacheVolume: false` (a server per container) or
  `window.restoreWindows: one` would avoid it at a permanent cost.
- **Slow shutdown with containers**: rootless containers started outside systemd (VS Code
  devcontainers, distrobox) kept their conmon scopes alive until the 90 s stop timeout.
  `podman-stop-all.service` (user) runs `podman stop --all` when the session ends, and
  `user.conf.d/50-stop-timeout.conf` caps any user unit or scope at 15 s.
- **Update notifications** (`bootc-update-status`, `bootc-update-notify`; the KDE layer's until
  2026-12-16, when sway and mango got them too): `bootc-update-status` is the waybar indicator's
  (`arkdep-update-status`) logic as `key=value` lines (`state` staged, failed or none, `key`,
  `summary`, `body`), read by the notifications and KDE's tray indicator. The package count of a
  staged image needs the image's list from the build server: fetched once per image and cached in
  `$XDG_RUNTIME_DIR` (the tray runs the script every 5 minutes). Offline, `changed_packages` still
  prints 0 (awk on empty input): only a count from a list that downloaded is used or cached.
  `bootc-update-notify` (user, `graphical-session.target`, ordered after the notification server,
  `plasma-plasmashell.service` or `mako.service`, but not after the target: KDE layer, below)
  shows the state once per key per session (`$XDG_RUNTIME_DIR/bootc-update-notified`), since
  `bootc-update` rewrites its status every 4 hours. Its `.path` watches `/run/bootc-update/staged`.
  `bootc/test` checks the indicator only when `arkdep-update-status` is in the image.
- **Syncthing** (since 2026-12-18; until then a dotfiles unit ran the userland box's through
  `distrobox-enter`): the package's user unit, which each user enables (dotfiles `./install
  syncthing`). `10-workstation.preset` disables it: a packaged unit with no line there is enabled
  for every user (so was this one in its first image), with new keys and no folders. The state
  stays in `~/.local/state/syncthing` and the package is the same Arch one as the box's, so nothing
  to migrate, but never two instances on it: the box's unit was stopped before the host's started.
  Off the box, replacing the box no longer stops the sync.
- Its user units are enabled by `10-workstation.preset` (until 2026-11-30 by the sway layer's, which
  the KDE layer would have lacked), and `libnotify` is listed for `deploy-userland` and the update
  notifications. A prefix drop-in (`podman-.service.d/system-users.conf`) gives every
  `podman-*.service` user unit `ConditionUser=!@system`: the `--global` preset enables podman's own
  (`podman-restart`, `podman-auto-update`, `podman-clean-transient`) for every user manager, and
  SDDM's greeter runs one as `sddm`, where podman logged "no subuid ranges found for user" (first
  KDE test, 2026-11-30). `podman.service` (no dash in the name) is not matched.

Dev module (`layers/modules/dev`, since 2026-12-19, the P14s's images):

- **Image or box**: what decides is how often a package changes and whether it can wait for a reboot,
  not its size: the layers are per package, so a tool is downloaded again only when it changes. Of
  the 846 and 883 MB that two weekly userland images added (2026-12-06 and 13), VS Code and Brave
  were about 600. On the host, a weekly image adds 480 to 630 MB, the kernel and the initramfs 240 of
  them. There are 128 layers at most: more packages also mean more of them sharing one.
- **`aur.list`**: `apply-layers` installs it with the Containerfile's `/tmp/pacman-aur.conf`, which it
  removes at the end: the image's `pacman.conf` has no `[aur]`. The package must already be published
  there, so a new one needs a `build-aur` before the image; `ci/check` only sees that it is listed.

Flatpak module (`layers/modules/flatpak`, since 2026-11-30):

- Flathub is the package's `/usr/share/flatpak/remotes.d/flathub.flatpakrepo`, added to the system
  installation by flatpak itself. Apps an image ships are `.preinstall` files in
  `/usr/share/flatpak/preinstall.d` (`flatpak-preinstall(1)`, flatpak 1.18: a host's own list,
  `t480-kde`: Brave, KRDC); `flatpak preinstall` syncs the installation with them, removing what a
  newer image dropped and leaving uninstalled what the user removed. The apps themselves stay in
  `/var/lib/flatpak`, out of the image: baking them into `/usr` would need a read-only extra
  installation and a new image for every app update.
- Timers, not `network-online.target`: nothing waits for the network at boot (base layer), and
  with NetworkManager (KDE layer) `NetworkManager-wait-online` would fail every boot away from a
  network, a failed unit that boot counting reads as a failed update. `flatpak-preinstall`
  ignores its failures (`-`, it runs 2 minutes after boot, then every 15); `flatpak-update` runs
  15 minutes after boot and then daily, without `Persistent=` (a missed run would start at boot).
  Offline, `flatpak preinstall` may also just say "Nothing to do" and succeed. Hourly retries left
  the first `t480-kde` install without Brave overnight: no Wi-Fi at the first try, and
  `OnUnitActiveSec=` counts monotonic time, which stops while suspended.

wlroots-session module (`layers/modules/wlroots-session`, since 2026-12-15; the part of the sway
layer that mango shares, `desktop/sway` and `desktop/mango` go after it):

- **Menus**: every system menu is a rofi script in `usr/bin` (e.g. `power-menu`, bound to
  `$mod+Shift+e` and the waybar power button), using the system theme (`/etc/rofi.rasi`). Do not add
  GTK menus (waybar `menu-file`) or swaynag dialogs. The shortcuts menu is each desktop's
  (`keys-menu`, `mango-keys`).
- **Light/dark mode**: `darkman` (started by `graphical-session.target`, location in
  `/etc/xdg/darkman/config.yaml`) runs the scripts of `/usr/share/darkman` (`desktop-theme`, and
  `wallpaper`, the desktop layer's) with `light|dark` at sunrise and sunset (`darkman toggle`:
  `$mod+Shift+t`, power menu). `desktop-theme` sets gsettings `color-scheme` (apps through
  xdg-desktop-portal-gtk), `gtk-theme` (`adw-gtk3[-dark]`; icons stay Adwaita), the rofi theme
  (`~/.local/share/rofi/themes/current.rasi`) and the mako mode `light`; `wallpaper` switches the
  wallpaper folder (`~/.local/share/wallpapers/{dia,nit}`). Waybar, foot and VS Code (no
  `window.autoDetectColorScheme` in the dotfiles) stay dark on purpose. New themed components belong
  in `desktop-theme`.
- **The session's units** hang from `graphical-session.target` (`WantedBy`, `PartOf`, `After`,
  `Requisite` for waybar and the portal), which `sway-session.target` and `mango-session.target`
  bind. Its `StopWhenUnneeded` does not stop it when the compositor's target stops: `Requisite=`
  keeps it needed, and stopping only `sway-session.target` left waybar and swayidle restarting with
  no display (2026-12-15). So `power-menu` stops `graphical-session.target` itself before the
  compositor quits, from a scope of its own (`systemd-run --scope`): from the bar's button it runs
  inside `waybar.service`, and the stop killed it before the quit (sway stayed, with no bar; a
  stand-in unit, 2026-12-15). `graphical-session.target.d/darkman.conf` wants darkman (its own
  `[Install]` says `default.target`, disabled by the preset).
- **Desktops**: `power-menu` tells mango by `MANGO_INSTANCE_SIGNATURE`; anything else that talks to
  the compositor (the wallpaper, the shortcuts menu, the bar's left side) is the desktop layer's.
- **Lock screen**: `lock-screen` (`swayidle.service`, `power-menu`) runs swaylock with each
  monitor's wallpaper, which the desktop layer's `/usr/share/lock-screen/wallpapers` prints
  (`<output>: <image>` lines, `*` for every output; black without it). swaylock runs every image
  path through `wordexp(3)`: quotes, `$`, globs and repeated spaces in a file name would be
  expanded or dropped, so it gets links with the output's name in `$XDG_RUNTIME_DIR/lock-screen`.
  Tested 2026-12-16 in a headless mango (its own `XDG_RUNTIME_DIR`, no session bus) with wpaperd and
  a file named `it's 'a' $HOME  *.jpg`; the sway hook with stand-ins for `swaymsg` and `swaylock`.
- **Screens off**: `swayidle.service` turns them off a minute after a lock, through the desktop
  layer's `/usr/share/swayidle/screens off|on`: `timeout 660` after its own lock, `timeout 60` only
  while swaylock runs (a lock from the menu; `pgrep -xU %U`, the specifier checked in a user unit),
  each with `resume ... on`. A resume whose timeout did nothing finds nothing to wake.
- **Secret Service** (since 2026-10-08; the sway layer's until 2026-12-15): `gnome-keyring` (11 MB
  with gcr and gcr-4; `oo7` has fewer dependencies but takes 25 MB and is 0.6), started by
  `gnome-keyring-daemon.socket` (user preset) and unlocked at the tty login by `pam_gnome_keyring`
  in `etc/pam.d/login` (overrides util-linux's file: keep it in line with it) and kept in sync on a
  password change by `etc/pam.d/passwd` (shadow's). Brave and VS Code run in the userland box and
  reach it on the host's session bus, but on sway and mango they do not detect it: the dotfiles set
  `--password-store=gnome-libsecret` (`brave-origin-flags.conf`, `~/.vscode/argv.json`) once the images
  have the keyring. Check with `secret-tool store --label=t a b` and `secret-tool lookup a b`.
  gcr-4 also brings `gcr-ssh-agent`, which sets `SSH_AUTH_SOCK` for the systemd user manager: the
  user preset disables it (and openssh's `ssh-agent.socket`), SSH keys are gpg-agent's. The user
  preset has no `disable *`, so every packaged user unit with an `[Install]` section is enabled.
- **gvfs** (since 2026-10-21, the sway layer's until 2026-12-15; in the userland box before): GIO
  reaches `smb://` only where a gvfs daemon runs, so it went to the host, where the file dialogs
  are. The host's gvfsd-fuse mounts shares under `/run/user/<uid>/gvfs/smb-share:...`, which the
  boxes see because `/run/user/<uid>` is `rslave` in them; a gvfsd started in a box (the old
  `org.gtk.vfs.Daemon.service`) mounted it in the box's namespace only. Thunar in the box keeps
  `gvfs` (GIO's client module) and talks to the host's daemon over the session bus, so it still
  opens `smb://` and mounts shares. gvfs adds ~11 MB of packages (smbclient the most) and no user
  unit with an `[Install]` section (all D-Bus activated).
  This does not reach the goal it was moved for (saving a browser download straight into a share):
  Brave's save dialog is xdg-desktop-portal-gtk's (1.15.3), which never sets the GtkFileChooser's
  `local-only` FALSE (GTK3 defaults it TRUE), so it has no *Connecta al servidor* and hides every
  non-native (`smb://`) bookmark. A share appears in it (native FUSE path, under *Altres
  ubicacions*) only once Thunar has mounted it. Kept anyway: Thunar is unchanged and any file
  dialog can then browse a mounted share; a Syncthing outbox is the clean one-click save into a
  share (homelab `docs/`).
- **imv and mpv** (since 2026-12-19, in the userland box before): the defaults of
  `etc/xdg/mimeapps.list`, which the boxes' apps reach through `host-open` (`userland/`), whose
  `mimeapps.list` has the same types: change both. `pipewire-jack` is listed because ffmpeg and waybar
  need a `jack`, and pacman alone picks jack2.
- **`xdg-open`** (since 2026-12-20; until then nothing opened a link or a file from the host's terminal) is
  ours, over `gio open`: xdg-utils' own finds no application for Markdown, JSON or Python, which have the
  text's only as a parent type. A package that needs xdg-utils would fail the build on that file. Web links,
  PDFs and directories go to the userland box by the launchers it exports (`userland-*.desktop`, named in
  `mimeapps.list`: a renamed export needs the change there). `setsid`, because closing the tmux window it ran
  in closed the application. `xdg-terminal-exec` is what GIO runs for `Terminal=true` (nvim): it knows no foot.
- **Music module** (`custom/music`, `music-status`, Python; since 2026-11-09, in place of waybar's
  `mpd` module, which showed "Disconnected" with no MPD server): it finds squeezelite's
  established connection to port 3483 in `/proc/net/tcp` (the box shares the host's network). Its
  peer is the Lyrion server and its local address the player's `ip` in Lyrion's `players` list;
  the status comes from the JSON-RPC API on Lyrion's web port (9000). So no configuration and
  nothing of the network in the repository. Right after squeezelite reconnects (a restart, a
  resume) Lyrion may still list the port of the dead connection: it then takes the connected
  player at the same IP (the first version stayed hidden after quick restarts), or else the one
  with the machine's name, which the dotfiles' unit gives squeezelite: reconnected through another
  interface (docking), Lyrion kept the old IP and the module stayed hidden (2026-12-24). `python`
  is listed in this module for it, though apparmor already pulls it in.
- **Firmware module** (`custom/firmware`, `firmware-update-status`, Python; 2026-12-15):
  `fwupdmgr get-updates --json` as the user (D-Bus, no polkit), which also lists the updates a
  closed lid holds back (`Problems: lid-is-closed`, flag `updatable-hidden`): the tooltip marks
  them. The call starts fwupd (D-Bus activated, about 50 MB resident) when it is not running. The
  click runs in a scope of its own, as userland's, and refreshes the module (SIGRTMIN+10) once
  fwupdmgr ends. KDE has no such module: Discover's fwupd backend notifies in the tray.
- **Fonts** (since 2026-12-17; the bar was JetBrains Mono, rofi Adwaita Mono): Adwaita Sans,
  GTK's default, named in waybar's `style.css`, the rofi template, sway's `font` and, for what asks
  for `sans-serif` or `system-ui` (mako, swaylock), `etc/fonts/conf.d/52-wlroots-session.conf`.
  Without that rule `system-ui` got the first font installed, Adwaita Mono; rofi too, as
  upstream's template asks for Roboto, never installed. Not in `/etc/fonts/local.conf` (workstation
  module, mounted in the boxes): the KDE image has Adwaita Sans too (gtk3 pulls `adwaita-fonts`),
  and its `sans-serif` would change. The boxes' GTK apps (Thunar, Brave's interface) take it from
  `font-name`, unset in the dconf database they share with the host (the schema's default, Adwaita
  Sans 11); their `sans-serif` stays Liberation Sans (userland image). In waybar: `tnum`, as
  Adwaita Sans's digits are proportional (a module changed width with its values), and GTK 3's CSS
  takes `font-weight` only in hundreds: `450` is "unknown value for property", and a reload with
  such an error ends waybar (exit 1).
- **Waybar icons**: glyphs of JetBrainsMono Nerd Font, the fallback after Adwaita Sans. It lacks
  Font Awesome 5/6 codepoints (e.g. `U+F590`, `U+F769`): use Nerd Font glyphs (`md-*`), but not for
  two states of one icon: `md-*` are drawn smaller than `fa-*` (the muted speaker was). Adwaita
  Sans has glyphs of its own in the private use area (`U+E000`-`U+E2DC`, `U+EE01`-`U+EEE1`,
  `U+F6C3`), which would replace a Nerd icon there: check new ones with `fc-list ":charset=<hex>"`
  (JetBrainsMono listed, Adwaita Sans not). Some icons draw past their width over what follows (the
  speaker covered two spaces of Adwaita Sans): to set two parts of a module apart, use wider spaces
  (`U+2003`, `U+2002`). Every module puts the icon before its value since 2026-12-20 (a label;
  waybar's example config has it after), so that space matters in each, the `*-status` scripts' too.
- **Microphone mute LED** (P14s, 2026-12-20): the digital microphone is a card of its own (`acp`)
  without a mute control, so the kernel ties the LED to the analog one's `Capture Switch`, off while
  that microphone is unused: LED always on. alsa-ucm-conf has the fix (`HDA/HDA.conf`: a `Mic ACP LED
  Capture Switch` attached to the LED instead), in a boot sequence that only `alsactl` runs, as root:
  hence `alsa-utils` in `host/p14s`. It stops with "card 1 lock error" without `/var/lock`, a link of
  the filesystem package that goes with the image's `/var`: in `bootc-base-dirs.conf` since then
  (Containerfile). What the LED follows: `/sys/class/sound/ctl-led/mic/card*/list`.
- **Waybar config**: module settings and the layout live in `/etc/xdg/waybar/bar.jsonc`, the
  compositor's modules (workspaces, mode, window: `sway/*`, `mango/*`) and settings (mango's
  `layer`) in the desktop layer's `compositor.jsonc`; `config.jsonc` only lists the bars per
  output and includes both (the first file that sets a key wins; waybar merges objects key by
  key). The external monitors' bar overrides `modules-right` without `backlight` (keys in the
  including bar win), so add or remove right-side modules in both lists. Test a change with
  `waybar -c <copy>/config.jsonc` (rewrite the absolute include path to the copy).

Sway layer (`layers/desktop/sway`: sway itself, on top of the wlroots-session module):

- **sway autostart** (`etc/zsh/zlogin`): a login shell starts sway only when `$TTY` is `/dev/tty1`.
  It used `XDG_VTNR -eq 1`, which every process of the graphical session inherits: after an attach
  over SSH, tmux marks `DISPLAY` and `WAYLAND_DISPLAY` removed in that session
  (`update-environment`), so each new window or pane ran zlogin, tried a second sway and closed at
  once (2026-10-12). A `~/.config/zsh/.zlogin` turns it off.
- **Shortcuts menu**: `keys-menu` (`$mod+F1`) lists the `bindsym` lines of the running sway config:
  when adding a binding with a new kind of command, add its Catalan description to `describe()`
  there (otherwise the raw command is shown).
- **Wallpaper**: `pickwall` (`pickwall.timer`, every 5 minutes, and the darkman hook
  `/usr/share/darkman/wallpaper`) gives every monitor one image of the mode's folder through
  `swaymsg output * bg`; `wallpaper-menu` (`$mod+Shift+w`) the chosen one. Both write it to
  `$XDG_RUNTIME_DIR/wallpaper` for the lock screen's hook: sway's IPC (`get_outputs`) does not
  tell an output's background. Screens off: `output * power off|on` (`usr/share/swayidle/screens`;
  `power` does not enable the panel disabled with the lid closed), not tested on sway.

Mango layer (`layers/desktop/mango`, the `p14s-mango` image, since 2026-12-14, a trial):

- Beside the sway layer since 2026-12-15 (on top of it the day before: a trial that left the daily
  images' layer almost alone): what both share is the wlroots-session module, and the image has no
  sway. `host/p14s` still brings `/etc/sway/config.d/60-outputs.conf`, unused here.
- The session: mango imports its environment and starts its package's `mango-session.target`, which
  binds `graphical-session.target`, where the module's units hang. Quitting other than through
  `power-menu` (which stops the target first), mango stops `graphical-session.target` without
  waiting: waybar, wpaperd and foot's server lose the display first and stay "failed" until the next
  login, which starts them as usual.
- **Border colours** (transparent since 2026-12-17): `client_draw_border` (`src/animation/client.c`,
  0.19.15) sizes the border rect to the whole window and cuts the surface's area out of it with a
  clipped region of the same corners, `border_px=0` too. scenefx 0.5 anti-aliases both edges, so
  each anti-aliased pixel of a rounded corner kept about a(1-a) of the border colour: `#444444`
  (inactive) gave dark pixels on light windows (`#BBBCB9` between a `#FEE68B` wallpaper and a
  `#E0E3E8` window), `#c66b25` (focused) an orange tint. Every state's colour is transparent; the
  overview's cell frames (`workspace_overview_border_width`, 2) use `focus_color` and
  `border_color` too, and are gone with them. A focus-only glow is not possible: the shadows have
  one colour for every window (tried instead: `border_px=2` and a `focus_color`, not kept).
- **Focus** (sway's until 2026-12-17): `pointer_focus` (`src/input/pointer.c`) focuses on motion
  only (its `time` is 0 for the warps and the rearrangements) and never during a drag.
  `warp_cursor` always moves the pointer to the centre, also when it is already inside, and only
  in `focusdir`, `focusstack`, `focusmon` (the monitor's centre), `exchange`/move and `tagmon`;
  `focuslast` and the tag changes do not.
- **Bar on the top layer** (since 2026-12-18; waybar's default, `bottom`, before): mango puts the
  popups of a surface below the top layer in `LyrTop`, above the windows (`src/manage/layer.c`),
  but closing the workspace overview (`wsov_restore_direct_layers`,
  `src/workspace_overview/layer.c`, 0.19.15 and still 0.19.17) moves them to the surface's own
  layer, for the bar `LyrBottom`, under the windows: the tooltips of that monitor's bar stayed
  under its windows (seen through foot's alpha) until waybar was reloaded. A top-layer surface's
  popups go back to `LyrTop`. The cost: a floating window goes under the bar (fullscreen ones still
  cover it, `float_full_to_top=0`).
- **Wallpaper**: `wpaperd` (`wpaperd.service`), because mango never animates the background layer
  (`src/animation/layer.c` leaves out the background and bottom layers: a new swaybg over the old
  one shows at once). `wpaperd-config` writes its configuration to
  `$XDG_RUNTIME_DIR/wpaperd/config.toml`: as the unit's `ExecCondition` (no image: the unit is
  skipped, not failed) and from the darkman hook `wallpaper` at each switch. The key is
  `transition-time`: 1.3.0's man page says `transition_time`, which it ignores (300 ms). A rewritten
  file is reloaded 0.5 to 2 s later, and a monitor then keeps its image until its turn (up to
  `duration`); `wpaperctl next-wallpaper` right after the write still took the old folder. So
  `wpaperd-config` also gives each monitor an image of the new folder (`wpaperctl set-wallpaper
  <image> <monitor>`, which pauses that monitor's slideshow, then `resume-wallpaper`), and writes
  nothing when the folder is the same (a reload alone changes nothing visible, but the check keeps
  it quiet). An empty file (a write caught halfway) leaves wpaperd running with its images.
  `wallpaper-menu` uses `set-wallpaper` alone: the choice stays until the next switch. Random
  sorting is drawn per monitor: two can show the same image. The lock screen's hook
  (`/usr/share/lock-screen/wallpapers`) is `wpaperctl all-wallpapers`, whose lines are already
  `<output>: <image>`.
- **Screens off** (`usr/share/swayidle/screens`): `sleep_monitor` powers a monitor off and keeps it
  in the layout with its windows (`only_sleep`: `handle_output_layout_change` skips its
  `monitor_close`, unlike `disable_monitor`), but takes one monitor per call (the first its spec
  matches, 0.19.15). `off` sleeps every monitor of `mmsg get all-monitors` with a width (the
  panel taken out with the lid closed has 0) and notes them in `$XDG_RUNTIME_DIR/screens-off`; `on`
  wakes those only, or it would light the closed panel. `mmsg`'s `active` is the focused monitor,
  not a powered one. Tested 2026-12-16 in a headless mango (three outputs, one disabled, a window on
  each of the others, swaylock running): swayidle's timeout slept both (grim could not capture
  them), the windows stayed, `on` woke them to the lock screen and left the disabled one off.
- **wpaperd's cost** (headless mango, two 2560x1440 outputs and a 1920x1080 one, 2026-12-15): per
  change 0.15 s of CPU and 0.18 s of GPU in wpaperd, next to nothing in mango; 46 MiB PSS and
  225 MiB of VRAM (its GL textures; to check on the P14s, where mango already holds ~680 of the
  iGPU's 2048 MiB). awww 0.12 (formerly swww) was left out: its transitions are drawn by the CPU
  (0.7 s in awww and 0.35 s in mango per change, 72 MiB of shared buffers), and an output it did not
  know (a dock's new connector name) stayed blank until the next change.
- Waybar rather than mangobar (0.2.3, 2026-12-14): Waybar 0.16 has `mango/*` modules, and mangobar
  has no tooltips, no JSON output for custom modules (the class and tooltip of our three
  indicators), no temperature module, and only an AUR `-git` package.
- `disable_monitor` does not survive a config reload (`reapply_monitor_rules` turns every output on
  again, and `auto_reload_config` reloads on each save): hence the `exec=` line that checks the lid.
  `exec` runs before the rules are applied, but `mmsg`'s request waits for the event loop, after
  them.
- The config: a value has 255 bytes at most; a `bind`'s arguments are split at commas; with two
  equal binds the first one wins and `mango -p` exits 1. A `source_optional` file is watched only if
  its directory exists when the config is read.
- mango remembers the monitor a window had to leave only by its connector name (`oldmonname`, in
  0.19.15 and on main, 2026-12-15), and the dock's MST connectors get new numbers on a hot replug
  (DP-4 and DP-5 at boot, DP-6 and DP-7 once the monitors were switched off and on, 2026-12-15): the
  windows stayed on the first monitor back. `mango-window-homes` remembers monitors by EDID, falls
  back to a monitor's place (panel, first or second from the left) at another dock, and moves
  windows with `mmsg dispatch client,<id>,tagmon,^<name>$,1` (the 1 keeps the tag). Moves made
  while the monitors change, and its own, are not the user's: only a move between two monitors
  that are both on is remembered.
- `mmsg watch` sends the whole state with every event, one per frame while windows animate. A
  reader must drain it all the time, also while it dispatches: mango drops a watch whose socket is
  full, and `mmsg` then ends as if mango had gone (the first `mango-window-homes` died so, and
  forgot every window).
- `enable_monitor` (the lid opened while docked) does not apply the monitor rules: in the headless
  test the panel came back after the other outputs (x 6400) instead of at 0,540. Not seen on the
  P14s yet.
- Tested in a container with systemd (the userland image, the packages and overlays of the image's
  layers but base, laptop and workstation), `WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=3` and the
  render node: the units, the shortcuts (a virtual keyboard with the `es` keymap; `wtype -M logo -k`
  does not trigger binds, its keycodes are its own), the rules, `wtype`'s text, the lock, the exit,
  the wallpaper (a darkman switch, the menu with a stand-in `rofi`). The `p14s` layers the same way
  for sway, whose binary has `cap_sys_nice`: its exec fails in the container (`Operation not
  permitted`) until `setcap -r /usr/bin/sway` there. The
  container needs a machine-id before its first boot (`systemd-machine-id-setup`), or dbus-broker
  fails. Not testable there: the lid, the monitor rules by serial number, the touchpad, suspend.
- `mango-window-homes`, in a headless mango without systemd (`WLR_HEADLESS_OUTPUTS=0`):
  `create_virtual_output,DP-6` names a new output (`eDP-1` for the panel, a dock coming back under
  other names), `disable_monitor` stands for unplugging (the same `monitor_close`;
  `destroy_all_virtual_output` takes the panel's output too), monitor rules by name give the
  places, and EDIDs bind-mounted over `/sys/class/drm` give the serial numbers.

KDE layer (`layers/desktop/kde`, the `t480-kde` image, since 2026-11-30):

- **Presets**: `70-kde.preset` sorts before the laptop module's and the base layer's (first match
  wins), so its `disable` of `systemd-networkd`, `systemd-networkd-wait-online` and `iwd` beats
  their `enable`. Named `80-kde.preset` it would still sort before `80-laptop.preset` (k < l), but
  only by the alphabet. NetworkManager uses its own DHCP client, whose default client identifier is
  the MAC (`ClientIdentifier=mac` of the networkd files, above), and `systemd-resolved` through the
  stub `resolv.conf` link of the base layer, which it detects by itself.
- **SDDM** on Wayland in KWin (`sddm.conf.d/10-wayland.conf`): without it SDDM starts an X server
  (`xorg-server` is a dependency of sddm anyway). Its keyboard layout comes from systemd-localed
  (`--locale1`), which reads `/etc/X11/xorg.conf.d/00-keyboard.conf`; the Plasma session's is
  `/etc/xdg/kxkbrc`. `vconsole.conf` (base) is the console's only.
- **KWallet**: sddm's own `/etc/pam.d/sddm` already has `-auth`/`-session` lines for
  `pam_kwallet5` (and `pam_gnome_keyring`, absent here), so the layer ships no PAM file.
  `kwallet` provides `org.freedesktop.secrets` (`ksecretd`), like gnome-keyring: never both in one
  image, they would race for the name.
- **Package choices** (checked in an Arch container, 2026-11-30): `pipewire-jack`, or pacman picks
  `jack2` for Plasma's `jack` dependency; `noto-fonts` satisfies sddm's `ttf-font`; Plasma 6.8
  pulls no phonon backend. `discover` without `packagekit-qt6`: its pacman backend would offer
  updates that cannot be applied on a read-only `/usr`. TLP has no power-profiles-daemon API, so
  Plasma's power profiles stay hidden (`power-profiles-daemon` conflicts with TLP).
- **Launcher icon**: `archlinux-logo.svg` in hicolor (also the os-release `LOGO`, KInfoCenter),
  set on Kickoff by a plasmashell update script (`usr/share/plasma/shells/org.kde.plasma.desktop/
  contents/updates/`). plasmashell runs each such script once per user (`plasmashellrc`,
  `[Updates] performed`), on a new profile too, right after the default layout
  (`ShellCorona::load` in plasma-workspace), so no layout or look-and-feel package of our own is
  needed; scripts under the user's own data directory are skipped (`pendingUpdateScripts`).
  `apply-layers` rebuilds the icon caches after the overlays.
- **Update scripts** (the same directory: the launcher icon, `taskview-instead-of-pager.js`,
  `dolphin-pinned.js`, `slideshow-wallpaper.js`): a widget's `currentConfigGroup` starts at its settings (libplasma's
  `Applet::config()` is the applet's `Configuration` group), so main.xml's `General` is
  `["General"]`; `["Configuration", "General"]` reads and writes a group nobody uses (a version of
  these scripts did). A widget's `index` is its place in the panel's saved `AppletOrder`, which a
  new profile does not have when the scripts run: -1, and setting an index then put Task View
  first; the script saves the order the widgets came in first. `writeConfig` of a list takes a
  JavaScript array (below). libplasma gives every new desktop `org.kde.image`
  (`ContainmentPrivate::defaultWallpaperPlugin`, no setting): the slideshow reaches existing
  desktops through the update script, the desktops of screens plugged later through
  `plasma-panels-all-screens` (a copy of the first screen's wallpaper and its `Wallpaper` config
  group), and a reset layout through the layout (dotfiles-plasma's sets it). The slideshow's
  default `SlidePaths` is `preferred://wallpaperlocations`: no folder needs writing.
- **Panels on every screen** (`plasma-panels-all-screens`, its user unit): desktop scripting over
  D-Bus. `writeConfig` hands the value to the running widget's settings schema (its live state)
  and writes the entry; a list given as text became one item (the copy's task manager showed one
  blank launcher), so each value goes as KConfig splits it (`readConfig(key, [])`): a list unless
  it is exactly one item. `configKeys` and `configGroups` are references (Qt 6 reads a list
  property again at every access): entering the first group ended the loop over the others
  (anubis: `ConfigDialog`, first once the widget's settings were opened, and its `General` with
  Kickoff's icon and the launchers left out); the script copies them to arrays first. At a
  login the first copy waits 5 seconds once the first screen has a panel: plasmashell runs its
  update scripts as it starts, and a widget removed by one (the pager) stays listed until its
  `deleteLater`, while `destroy()` has already deleted its config group, `transient` mark
  included, so a script cannot tell it apart. A copy at once took the pager along (munsa's first
  login on the T480: both selectors on the second screen). Writing the entries behind the widget's back (`ConfigFile` of the
  appletsrc, as `ShellCorona::clonePanelTo` copies them) does not reach the running widget, even
  with `reloadConfig`, and the task manager then writes its running launchers back: Plasma's
  defaults stayed on the copy, after a restart too. The trigger is udev's drm events (`udevadm
  monitor` works unprivileged): libkscreen 6.8 runs its backend in process, with no D-Bus signal
  to watch. Plasma saves a panel's view settings (thickness, floating) a few seconds after a
  change: a restart of plasmashell right after a copy lost them (a test artifact). Tested with two
  virtual outputs (`kwin_wayland --virtual --output-count 2`, the session below): the default
  panel and dotfiles-plasma's, a second run copying nothing, a removed copy staying removed.
- **Power** (`etc/xdg/powerdevilrc`, system defaults under a user's own file): `[AC]
  [SuspendAndShutdown]` `AutoSuspendAction=0`, `LidAction=0` (no action; PowerDevil's
  `PowerButtonAction` values). PowerDevil 6.8's own defaults (`powerdevilsettingsdefaults.cpp`)
  suspend after 15 idle minutes on AC too, and on the lid unless an external monitor is connected
  (`InhibitLidActionWhenExternalMonitorPresent`), which a monitor turned off may not be. In a Plasma
  session PowerDevil holds logind's lid inhibitor: the base layer's `logind.conf` only acts at the
  login screen.
- **`fbcon=nodefer`** (`usr/lib/bootc/kargs.d/20-kde.toml`): with fbcon's deferred takeover (Arch's
  kernels) and `quiet`, the console never draws on the framebuffer, which keeps the firmware's
  picture; KMS shows it whenever no compositor holds the screen, between SDDM's KWin and the
  session's after the login (Lenovo's logo on the T480, under Plymouth's own picture). bootc applies
  `kargs.d` changes on updates too
  (`compute_new_kargs` with the booted root's, `bootc_composefs/boot.rs`).
- **No splash** (`etc/xdg/ksplashrc`, `Engine[$i]=none`): startplasma starts `ksplashqml` unless
  `ksplashrc`'s `Engine` says otherwise, and at every login whose global theme changed (the first
  one too: `~/.config/kdedefaults/package`) it writes `Engine=KSplashQML` to
  `~/.config/kdedefaults/ksplashrc`, which it puts before `/etc/xdg` in `XDG_CONFIG_DIRS`; applying
  a global theme does the same. A plain system default lost to it (`kreadconfig6` in the image,
  2026-12-01); immutable (Kiosk), it beats that file and the user's own.
- **faillock** (`etc/security/faillock.conf`, `deny = 10`, over the pam package's commented
  defaults): Plasma's lock screen authenticates as the user through the `kde` PAM service
  (`/usr/lib/pam.d/kde`, system-local-login, with pam_faillock). With Arch's `deny = 3`, one
  wrong password and two failures in the same second (a double Enter) locked the T480 for 10
  minutes; tries while locked run pam_unix too and count again. The lock screen says nothing of
  the lockout: `faillock --user <user>` shows it, as the user over SSH.
- **User units and `graphical-session.target`**: the target is ordered after the units it wants
  (`WantedBy=`), so a unit it wants must not be `After=` it; a `.path` is also ordered before its
  service. `bootc-update-notify.path` had `After=graphical-session.target`: an ordering cycle, and
  systemd dropped `bootc-update-notify.service` at every login (in the user manager's journal
  only; `bootc/test` ignores user managers).
- **Automatic light and dark theme** (`etc/xdg/kdeglobals`, `[KDE] AutomaticLookAndFeel=true`,
  `lookandfeelsettings.kcfg`): kded's `lookandfeelautoswitcher` takes the schedule from
  KNightTime (`knighttimed`, the night light's place below) and applies Breeze or Breeze Dark,
  appearance only (the layout stays), on idle (`AutomaticLookAndFeelOnIdle`, 5 minutes); startplasma
  picks the theme of the moment at login from its saved state. Only users who had switched it on
  had it (the T480's roger; a new user, munsa, stayed on Breeze at night, 2026-12-01). A user's
  `LookAndFeelPackage` (dotfiles-plasma's) still sets the first desktop's layout; the switch then
  replaces only its appearance, Breeze's anyway.
- **Night light** (`etc/xdg/kwinrc`, `etc/xdg/knighttimerc`: system defaults, which a user's own
  files override key by key): Plasma 6.8 splits it in two. KWin's `[NightColor]` only turns it on
  (`Active`) and sets the temperatures; its default mode, `DarkLight`, follows the schedule of
  `knighttimed` (package `knighttime`, settings in plasma-workspace's `nighttimesettings.kcfg`).
  Its automatic location goes through Qt Positioning, whose only plugin that finds one here is
  GeoClue's, and the image has no GeoClue: hence the fixed place (`Automatic=false`), the sway
  layer's. Checked in a Plasma session (below): `org.kde.KWin.NightLight` enabled and running,
  transitions starting at that place's sunset and ending at its sunrise.
- **`bootc/test-desktop`** (since 2026-12-01; run by `bootc/build` after the boot tests, for an
  image with `/usr/bin/plasmashell`): the session of "Trying Plasma" below, scripted, without the
  pointer (no extra packages in the container: pywayland would need the mirrors). Two outputs
  (`--output-count 2`), the copy service started with plasmashell as at a login, the checks through
  `evaluateScript` (one JavaScript printing `ok`/`FAIL` lines), the tray's `extraItems` in the
  appletsrc, `bootc-update-status` with a `/run/bootc-update/staged` written by the container's
  root, and the Task View widget's D-Bus messages sent by `qml` the way it sends them (a desktop
  created and made current, the overview toggled): what broke on the T480 (the signature) would
  fail here. Any line of plasmashell's log naming our plasmoids or update scripts fails it,
  warnings too: they announce a Plasma that will break them. Pitfalls met writing it: the work
  directory is the container's `/work` and the session runs as its user (mktemp's 700 left KWin
  waiting with no session); `timeout podman run` stops podman, not the container (its PID 1, bash,
  ignores SIGTERM): `podman run --timeout`; the vgem card is found under
  `/sys/devices/platform/vgem/drm`, loaded only when missing and unloaded afterwards. Checked
  against the published image (passed, 60 s) and the first `t480-kde` (2026-11-30: failed on every
  default it lacks).
- **Trying Plasma without the T480** (2026-12-01): a session of the image in a container on the
  build server, `kwin_wayland --virtual` with plasmashell inside (`--exit-with-session` script),
  screenshots with `spectacle -b -n -f` (`KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1`) and the pointer
  through KWin's `org_kde_kwin_fake_input` (`KWIN_WAYLAND_NO_PERMISSION_CHECKS=1`, a pywayland
  client: `python-pywayland` and `plasma-wayland-protocols` installed in the container). KWin needs
  a render device or its screenshot plugin crashes (`RenderDevice::eglContext()`), and the server
  has none: `modprobe vgem` for the test (`rmmod` after), its `card0` passed as
  `/dev/dri/renderD128` (dumb buffers are refused on render nodes) with `GBM_ALWAYS_SOFTWARE=1
  LIBGL_ALWAYS_SOFTWARE=1`, `--cap-add SYS_NICE` (kwin_wayland's file capability). Nested in a
  headless sway instead, KWin finds no render device either. In the session:
  `dbus-update-activation-environment WAYLAND_DISPLAY ...` (as startplasma: without it
  kactivitymanagerd fails and plasmashell creates no panel) and `QT_FORCE_STDERR_LOGGING=1` (Qt
  logs to the journal otherwise). Blur is off with software rendering: popups look translucent.
  Files of the checkout go over the published image's at the container's start (`cp -r` of the
  layer's overlay to `/`), so a change is tried before any build; what an image would hold in
  `/run` or on the ESP (`/run/bootc-update/staged`, a `+0-3` boot entry) is written by hand.
- **Tray indicator** (`distro-builder.updates`, a QML plasmoid in `usr/share/plasma/plasmoids`):
  the tray enables a plasmoid with `X-Plasma-NotificationAreaCategory` and `EnabledByDefault` for
  every user, existing ones too, once (`knownItems` in the tray's config, `PlasmoidRegistry` in
  plasma-workspace): a user who disables it keeps it disabled. `HiddenStatus` hides it, also from
  the tray's overflow. The state comes from the plasma5support `executable` engine (QML cannot read
  files: `XMLHttpRequest` on `file://` is off). *Comprova ara* runs `systemctl start
  bootc-update.service`, which polkit lets a `wheel` user do with a password, asked by Plasma's
  agent; *Reinicia…* calls `org.kde.LogoutPrompt` `promptReboot` (as the language KCM does).
  Its `executable` engine is plasma5support's, Plasma 5's data engines kept for porting (in
  Plasma 6.8 only Kickoff still imports the module): when it goes, the widget no longer loads
  and `bootc/test-desktop` fails; QML has no other way to run a command or read a file (the
  alternative is a C++ plugin).
  Breeze's `system-reboot` is the same arrows as `view-refresh`: the tray icon is our own
  `distro-builder-reboot-pending` (hicolor, `status`), Breeze's `system-reboot-update` with a dot
  instead of its arrow, `ColorScheme-Text` and `ColorScheme-Highlight` classes so Plasma recolours
  it (theme and accent colour).
- **Task View** (`distro-builder.taskview`, a QML plasmoid; in place of the pager, an update
  script above; dotfiles-plasma's layout adds it):
  - The button is a pinned app's size and hover: `Plasmoid.constraintHints: CanFillArea`, as the
    task manager (without it the panel adds margins around a compact applet: the icon came out a
    third smaller), the width and icon margins of the task frame's `normal` prefix
    (`widgets/tasks`, `LayoutMetrics.preferredMaxWidth` with icons only) and its launcher hover
    prefixes. The icon is `preferences-desktop-virtual` (System Settings' virtual desktops:
    coloured, drawn at 32 px); Breeze's `virtual-desktops` is a monochrome 24 px action.
  - The popup is one row (the new desktop's card on the right, as Windows'): the cards narrow down
    to fit 90 % of the screen, and each shows as many app icons as fit.
  - libtaskmanager's `VirtualDesktopInfo` has properties only in QML (no `requestActivate`,
    `requestCreateDesktop`...), so the widget reads the desktops through it (and a `TasksModel`
    per card, `filterByVirtualDesktop`) and changes them through KWin's D-Bus
    (`/VirtualDesktopManager`: the `current` property, `createDesktop`, `removeDesktop`; the
    overview is kglobalaccel's `invokeShortcut Overview` of the `kwin` component).
  - `org.kde.plasma.workspace.dbus`: the `signature` of a call is all its arguments as one struct,
    `"(ssv)"`, not `"ssv"`. Without the parentheses the arguments are dropped and the service
    answers "No such method ... (signature '')" (the first version). The plasmoids warn in the
    journal when a call fails.
  - The popup opens on hover (300 ms) and closes 400 ms after the pointer has left both the button
    and the popup (the popup's `HoverHandler`, read through `fullRepresentationItem`). Qt clears
    the hover of a window it hides (`handleWindowHidden`), so a closed popup never stays hovered.
  - Tested with a real pointer (above): hover, stay, leave, a click on the button, on a card, on
    the cross and on *Nou escriptori*. A centred taskbar moves the widget when the number of tasks
    changes. The tray indicator too: hidden, staged (icon, notification, popup, the reboot prompt),
    failed.
- **Window homes** (`usr/share/kwin/scripts/distro-builder.windowhomes`, a declarative KWin
  script, `EnabledByDefault`, which KWin honours unless the user's `kwinrc` `[Plugins]` says
  otherwise): KWin's own `PlacementTracker` (`workspace.cpp`, `outputLayoutId`) keys placements
  by the whole set of outputs (EDID identifier, serial and geometry of each), in memory, and
  restores a window only to a set it already lived on. At another dock, or a set never seen (the
  lid open instead of closed), windows stay where KWin evacuated them: through the placeholder
  output (`Placeholder-1`, the only entry of `Workspace.screens` while no monitor is on: the lid
  closed, undocked), all on the first monitor that comes (the T480, 2026-12-15: Brave left and
  Dolphin right at one dock, both left at the next). The rules are mango-window-homes', in
  `homes.js` (no KWin types: tested with `qml` offscreen, `QT_FORCE_STDERR_LOGGING=1`).
  - Identity: maker, model, serial (KWin's `serialNumber` falls back to the EDID's decimal
    serial); the connector name without one. The placeholder is left out.
  - KWin moves windows (evacuation, its tracker's restore) inside `updateOutputs`, before it
    emits `outputsChanged` (`screensChanged`): a move counts as the user's only while the set of
    monitors is the one of the script's last settle, which runs 1 s after the last change (a dock
    brings MST monitors one by one). Places are recorded only from a set that lost none: left one
    by one, the last monitor would take place 0. KWin's restore runs first; the script only logs
    (`window homes: <class> to <output>`) and moves what is still elsewhere.
  - `sendClientToScreen` (`Window::sendToOutput`) keeps the relative position, maximize and
    tiles, and does not touch virtual desktops. Per-output virtual desktops (a KWin 6.8 option, off
    by default) are not handled.
  - QML's `Item` has a `state` property: `property var state` collides (the record is `record`).
  - `isScriptLoaded` is true even when the QML fails; KWin prints its errors with the file's path,
    which `bootc/test-desktop` looks for in `kwin.log` (checked with a broken copy). Its two
    screens cannot tell the script's moves from KWin's own.
  - Tested 2026-12-15 on the T480, over SSH, in `dbus-run-session -- kwin_wayland --virtual
    --output-count 5 --socket <name> --exit-with-session <script>` with `XDG_DATA_DIRS` naming a
    copy of the script and a throwaway `XDG_CONFIG_HOME` (KWin saves the outputs' config there:
    a second run starts from the first's layout). Docks are output sets switched by
    `kscreen-doctor output.<n>.enable output.<n>.position.<x>,0 ...` (enabled without a position
    they overlap at 0,0 and the windows' output stays the first), windows are `qml` files with a
    `Window`, and helper scripts loaded through `org.kde.kwin.Scripting.loadScript` move
    windows and `print()` them (`QT_LOGGING_RULES=kwin_scripting.debug=true`). Virtual outputs
    have no EDID: identities are their names. Passed: two docks and back, a window moved by hand at
    the second, a window on another desktop.
