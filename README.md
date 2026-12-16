# antigravity-latest-bin

English | [简体中文](README.zh-CN.md)

Arch Linux packaging repository for the official prebuilt binaries of Google Antigravity 2.0 (`antigravity-latest-bin`). Install it from the pacman repository on the GitHub Release. The AUR package `antigravity-latest-bin` is deprecated, and CI no longer updates it.

## Install from the pacman repository

Repository URL:

`https://github.com/DBeidachazi/antigravity-latest-bin/releases/download/repo`

Pacman appends the database filename and the package filename to this Server. `x86_64` and `aarch64` each have their own database: a sync database keeps only one entry per package name, so the same `.db` cannot hold both architectures. The repository name in `pacman.conf` must match the database filename, and only the section that matches this machine's architecture should be added. On Arch, `uname -m` is `x86_64` or `aarch64`.

```ini
[antigravity-latest-bin-x86_64]
SigLevel = Never
Server = https://github.com/DBeidachazi/antigravity-latest-bin/releases/download/repo
```

```ini
[antigravity-latest-bin-aarch64]
SigLevel = Never
Server = https://github.com/DBeidachazi/antigravity-latest-bin/releases/download/repo
```

Write the section for the current architecture and install:

```bash
arch=$(uname -m)
sudo tee -a /etc/pacman.conf >/dev/null <<EOF

[antigravity-latest-bin-${arch}]
SigLevel = Never
Server = https://github.com/DBeidachazi/antigravity-latest-bin/releases/download/repo
EOF

sudo pacman -Sy
sudo pacman -S antigravity-latest-bin
```

The packages are not signed. `SigLevel = Never` in the repository section overrides the global `Required`, and only then will pacman install them.

The asset names pacman requests are the same as the filenames on the `repo` Release, for example:

- `antigravity-latest-bin-x86_64.db`
- `antigravity-latest-bin-x86_64.files`
- `antigravity-latest-bin-<pkgver>-<pkgrel>-x86_64.pkg.tar.zst`

For `aarch64`, replace `x86_64` in the names above with `aarch64`. Each new release overwrites these assets on the same Release.

## AUR

`antigravity-latest-bin` on the AUR is deprecated and is no longer updated. For new installs and upgrades, use the pacman repository above. This repository will not delete the AUR package, and CI no longer pushes to the AUR.

The package still provides `antigravity` (`provides=('antigravity')`) and conflicts with `antigravity` and `antigravity-bin`.

## Upstream release sources

- Official download page: `https://antigravity.google/download/`
- Official update API: `https://antigravity-hub-auto-updater-974169037036.us-central1.run.app/releases`
- Binary distribution: `https://storage.googleapis.com/antigravity-public/antigravity-hub/<version>-<build_id>/linux-{x64,arm}/Antigravity.tar.gz`

## Automation workflows

- **Automatic updates (`.github/workflows/update-aur.yml`)**
  - Runs every 6 hours on a schedule (`0 */6 * * *`), and can also be triggered manually from the GitHub Actions page with `workflow_dispatch` (optionally check `force_recheck` to force a fresh download and verification, or `force_publish` to force a rebuild and overwrite the pacman repository).
  - When a new version number or a new `build_id` for the same version is found, it automatically downloads and verifies the `x86_64` and `aarch64` archives, computes `b2sums`, updates `PKGBUILD` and `.SRCINFO`, and writes them back to the GitHub repository. It does not push to the AUR.
  - Using the current `PKGBUILD`, it builds packages for both architectures, generates a pacman database for each (`.db` and `.files`), and uploads them to the Release tag `repo`. Assets on that tag are overwritten in place; `.pkg.tar.zst` files from older versions are deleted after the new database is confirmed usable. If assets for the current version already exist, the build is skipped.
- **Manual `pkgrel` bump (`.github/workflows/bump-patch.yml`)**
  - Through `workflow_dispatch`, manually increments `pkgrel` by 1, republishes the pacman repository, and writes the change back to GitHub. It does not push to the AUR.
- **Automatic retry on failure (`.github/workflows/retry-aur.yml`)**
  - When the workflows above fail because of network instability or similar causes, they are retried automatically, up to the 3rd attempt. The workflows being retried are the ones that no longer include an AUR push.
