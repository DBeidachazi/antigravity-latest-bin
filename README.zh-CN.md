# antigravity-latest-bin

[English](README.md) | 简体中文

Google Antigravity 2.0 官方预编译二进制的 Arch Linux 打包仓库（`antigravity-latest-bin`）。请通过 GitHub Release 上的 pacman 软件源安装。AUR 包 `antigravity-latest-bin` 已弃用，CI 不再更新它。

## 从 pacman 软件源安装

软件源地址：

`https://github.com/DBeidachazi/antigravity-latest-bin/releases/download/repo`

pacman 把数据库文件名和软件包文件名接在这个 Server 后面。`x86_64` 与 `aarch64` 各有一份数据库：同步库按包名只保留一个条目，同一份 `.db` 不能同时收录两种架构。`pacman.conf` 里的仓库名必须和数据库文件名一致，并且只添加与本机架构相同的那一段。`uname -m` 在 Arch 上是 `x86_64` 或 `aarch64`。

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

写入当前架构并安装：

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

软件包没有签名。仓库段里的 `SigLevel = Never` 覆盖全局的 `Required`，pacman 才会安装。

pacman 请求的附件名与 Release `repo` 上的文件名相同，例如：

- `antigravity-latest-bin-x86_64.db`
- `antigravity-latest-bin-x86_64.files`
- `antigravity-latest-bin-<pkgver>-<pkgrel>-x86_64.pkg.tar.zst`

`aarch64` 把上面名字里的 `x86_64` 换成 `aarch64`。每次发布新版本都会在同一个 Release 上覆盖这些附件。

## AUR

AUR 上的 `antigravity-latest-bin` 已弃用，并且不再更新。新的安装和升级请使用上面的 pacman 软件源。本仓库不会删除 AUR 软件包，CI 也不再向 AUR 推送。

该包仍然提供 `antigravity`（`provides=('antigravity')`），并与 `antigravity`、`antigravity-bin` 互斥。

## 上游发布源

- 官方下载页：`https://antigravity.google/download/`
- 官方更新 API：`https://antigravity-hub-auto-updater-974169037036.us-central1.run.app/releases`
- 二进制分发：`https://storage.googleapis.com/antigravity-public/antigravity-hub/<version>-<build_id>/linux-{x64,arm}/Antigravity.tar.gz`

## 自动化工作流

- **自动更新（`.github/workflows/update-aur.yml`）**
  - 每 6 小时定时运行（`0 */6 * * *`），也支持在 GitHub Actions 页面通过 `workflow_dispatch` 手动触发（可选勾选 `force_recheck` 强制重新下载校验，或 `force_publish` 强制重新构建并覆盖 pacman 仓库）。
  - 发现新版本号或同版本新 `build_id` 时，会自动下载验证 `x86_64` 与 `aarch64` 压缩包，计算 `b2sums`，同步更新 `PKGBUILD` 和 `.SRCINFO`，并回写 GitHub 仓库。不会推送到 AUR。
  - 使用当前 `PKGBUILD` 构建两个架构的软件包，生成各自的 pacman 数据库（`.db` 与 `.files`），并上传到 Release 标签 `repo`。该标签上的附件会被原地覆盖；旧版本的 `.pkg.tar.zst` 会在新数据库确认可用后删除。若当前版本的附件已经存在，则跳过构建。
- **手动提升 `pkgrel`（`.github/workflows/bump-patch.yml`）**
  - 通过 `workflow_dispatch` 手动将 `pkgrel` 加 1，重新发布 pacman 软件源，并回写 GitHub。不会推送到 AUR。
- **失败自动重试（`.github/workflows/retry-aur.yml`）**
  - 当上述工作流因网络波动等原因失败时，最多自动重试至第 3 次尝试。重试的是不再包含 AUR 推送的工作流。
