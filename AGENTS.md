# distro-builder

@README.md

The user speaks Catalan; code, comments and commit messages are in English (short, sentence-style
subjects).

## Working here

- The build server (README) is reached over SSH as `admin`; its address is in the user's global
  CLAUDE.md. Never build on the laptops.
- Run `ci/check` before giving the user a commit: it must pass. A shellcheck warning that is
  intended gets a `# shellcheck disable=SCxxxx # reason` directive. It checks the files git
  tracks (`git ls-files`): `git add` new files first, or it passes without seeing them (the first
  `restic-backup` reached GitHub with a warning that way).
- Never add anything agent-related (Copilot, Claude, etc.) to commit messages or as a co-author.
- Each fact lives in one file: usage in the component's `README.md`, implementation notes and
  pitfalls in its `AGENTS.md`, which imports the README.
- Before giving the user a change, check it against that: a change of usage reaches the README of
  the component and every place that shows it (the main README, other components' READMEs,
  script headers and usage text, the `Containerfile` header comments with their build commands);
  a pitfall found on the way goes to the component's `AGENTS.md`; nothing is written in both;
  no infrastructure details (below).
- This repository is public: document only the project itself (what it builds, how and why), in
  files, comments and commit messages. Infrastructure details stay out: addresses, the other
  machines and their jobs, VM and container IDs, the file server and its paths, the cluster, work
  projects. They belong in the private homelab repo (`docs/`), which a document may point to.
  Docs and comments write the build server's address as `<server>`, files that go into an image
  or the ISO as `@SERVER@` (README, Build server).
- Code that reads such a file straight from the checkout must replace `@SERVER@` too, as
  `bootc/test` (the policy of its pull) and `install` (the server's registries.d) do: a
  `policy.json` with the placeholder matches no registry, and unsigned images pass without a word.

## System overview

- **Host OS**: bootc images (`bootc/layers`) on every laptop since 2026-12-14. Root is read-only
  (composefs), local changes in `/etc` are merged into each update's and `/var` is shared by all the
  deployments (`bootc/README.md`). Packages are not installed on the host at runtime: change a layer
  and rebuild. The arkdep recipes (`image/`) are still here, to be removed (`docs/todo.md`).
- **Userland**: everything interactive (VS Code, Brave, compilers; neovim and btop are also the
  host images') lives in the `userland`
  distrobox (Arch), created from the userland image built here (`userland/`, with the box
  manifest inside) by `userland-update` (host image, generic overlay), which `deploy-userland`
  (user unit `deploy-userland.service`) runs at the first login when the box is missing (on bootc,
  only for a user whose `~/.config/userland.conf` names the image). The user configuration is the
  dotfiles repo `vonbloom/dotfiles` (stow, `~/.dotfiles`; `bootc/install --dotfiles` clones it),
  which defined the boxes until 2026-10-09 (`default.ini`) and names their image since 2026-12-01
  (`userland.conf`).
- **Host config persistence** (arkdep only): `/arkdep/config` `migrate_files` copies listed paths
  from the running system into each new deployment (`cp -rp`, merged over the image). It includes
  `etc/passwd|shadow|group`, `etc/ssh`, `etc/systemd/network` (WireGuard `wg0`), `etc/nftables.d`
  (ports opened with `fw`), `var/lib/iwd`, etc.
  Local copies win over the image versions of the same files.
- **Users** (arkdep only): `arkdep-build` moves non-root accounts to
  `/usr/lib/{passwd,group,shadow}`, read through `nss-altfiles` (`altfiles` in `nsswitch.conf`). Do
  not remove either or system users disappear.

## Signatures

- Anything that deletes published files must delete their `.sig` too (`prune`, `aur/build` cleans
  orphan package signatures).
- `sign_stale` also re-signs a file newer than its signature: a second build of an image on the
  same day replaces `<recipe>-<date>.tar.zst` under the same name, and the kept signature made
  arkdep reject it ("BAD signature", p14s-2026-10-07).
- The installer gets `keys/distro-builder.asc` through `--build-context keys=../keys` (built into
  the ISO) and copies it to `/arkdep/keys/trusted-keys`.

## Other machines

- ThinkPad T480 (hardware info, tests of the `t480` recipe; its address is in the user's global
  CLAUDE.md): bootc `t480` image since 2026-10-08, reinstalled on 2026-10-18 (ext4 root,
  `bootc/install` keeping the home).
