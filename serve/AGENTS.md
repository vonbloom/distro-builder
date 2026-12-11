# Web server, status page and registry (`serve/`)

@README.md

- A build's duration counts from the line `lib/build-lock` logs once the build has the lock
  ("Build lock taken", found by `status-gen` with `journalctl --grep`): keep the two in line. Runs
  from before `lib/build-lock` have no such line and count from the unit's start. A running unit
  without the line is queued only if its loaded `ExecStart` uses `lib/build-lock`: a unit started
  before the `daemon-reload` that brought it in runs its old command and never logs it.
- A bootc build retried by `lib/retry-once` logs the line once per attempt and the last one counts:
  during the 30 min before the retry the duration still runs from the first attempt.
- `registry:2` is PID 1 in its container, where a signal without a handler does not kill: Go's
  runtime re-raises SIGTERM, survives it and exits with status 2. Every stop (a reboot, `install`,
  `bootc/prune`'s restart, `podman auto-update`) left `distro-registry.service` failed: all 45 stops
  from 2026-10-21 to 12-10. `REGISTRY_HTTP_DRAINTIMEOUT` makes the registry handle SIGTERM: it
  finishes the requests under way and exits 0. Keep it under podman's stop timeout (10 s), after
  which podman kills it.
