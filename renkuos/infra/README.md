# RenkuOS development build infrastructure

Scripts behind the build wrapper, the local development package repository and
the build-status surface. They are development tools, not part of the recipe
tree; none of them is packaged.

## VM side (copy to `/boot/home` on `renku-build`)

- `dev-build.sh <port> [--resume]` — the wrapper: wipes the port's work
  directory unless `--resume` is given, runs an unpack/patch-only pass, checks
  per-port source markers, then builds. Artifacts land in
  `/boot/home/dev-artifacts/<port>/<version>-<revision>/` with a
  `manifest.json` (input hashes, markers, environment, hpkg hashes).
- `dev-terminal.sh <title> <command...>` — launch a build in a Terminal window
  on the VM desktop so it can be watched; output also goes to the log.
- `dev-session.sh <name> <command...>` — the same idea over `abduco`, for
  attaching from another machine.
- `build-mesa.sh` — the Mesa-specific wrapper with a timestamped log under
  `/boot/home/logs/` and a `build-mesa.latest` symlink.

Haiku needs `LIBRARY_PATH=/boot/system/lib` for haikuporter; the wrappers set
it. One package-manager build per machine at a time.

## Host side

- `dev-repo-sync.sh` — pulls the newest hpkg of each name from the VM, rebuilds
  the local dev repository (`package_repo` from the cross-build tree) and the
  status files (`dev-status.py`). The repository keeps only the newest revision
  of each package name.
- `dev-status.py` — reads the build manifests and the repository and writes
  `status.json` (schema v1) and `index.html`.

Host-specific values (VM address, SSH key, repository URL and paths) come from
an untracked config file, `${XDG_CONFIG_HOME:-~/.config}/renku-infra.env`:

```sh
RENKU_DEV_REPO=$HOME/renkuos-dev-repo      # repository root (contains root/arm64)
RENKU_VM=user@renku-build
RENKU_SSH_KEY=$HOME/.ssh/remote
RENKU_PACKAGE_REPO=/path/to/package_repo   # from generated.arm64/objects/...
RENKU_PACKAGE_REPO_LIBS=/path/to/generated.arm64/objects/linux/lib
RENKU_REPO_URL=http://localhost:8099/arm64
```

The development repository and status surface are LAN/development only; the
public Renku repository is unchanged by these scripts.
