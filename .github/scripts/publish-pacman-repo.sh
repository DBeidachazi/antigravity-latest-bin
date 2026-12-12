#!/usr/bin/env bash
# Publish the current PKGBUILD to the fixed GitHub Release used as a pacman
# repository. Asset names are the filenames pacman appends to:
#   https://github.com/<owner>/<repo>/releases/download/repo
#
# The release tag stays "repo". New versions overwrite assets of the same name
# (--clobber) and, after the new database is confirmed present, delete older
# antigravity-latest-bin-*.pkg.tar.zst assets. Database files are replaced in
# place and are never deleted by the cleanup step.
#
# gh release upload --clobber deletes an existing asset before the new bytes
# are uploaded. A failed upload can leave that one asset missing until the
# next successful run; package files are uploaded before the databases so a
# database still being served does not point at a package that was removed.
#
# Usage:
#   publish-pacman-repo.sh
#   publish-pacman-repo.sh --self-test
#
# Optional env:
#   GH_TOKEN GITHUB_REPOSITORY   required unless --self-test or DRY_RUN=true
#   FORCE_PUBLISH=true           rebuild and upload even when assets exist
#   DRY_RUN=true                 build only; do not create or modify the release
#   PREFETCHED_SOURCES           host directory of upstream tarballs
#   PACMAN_REPO_TAG              default: repo
#   ARCH_BUILD_IMAGE             default: archlinux:base-devel

set -euo pipefail

tag="${PACMAN_REPO_TAG:-repo}"
image="${ARCH_BUILD_IMAGE:-archlinux:base-devel}"
script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "$script_dir/../.." && pwd)
pkgbuild="$repo_root/PKGBUILD"

pkgname=$(sed -n 's/^pkgname=//p' "$pkgbuild")
pkgver=$(sed -n 's/^pkgver=//p' "$pkgbuild")
pkgrel=$(sed -n 's/^pkgrel=//p' "$pkgbuild")

if [[ ! "$pkgname" =~ ^[a-z0-9@._+-]+$ || \
      ! "$pkgver" =~ ^[0-9]+(\.[0-9]+)+$ || \
      ! "$pkgrel" =~ ^[0-9]+$ ]]; then
  echo "错误: PKGBUILD 版本信息无效: ${pkgname}-${pkgver}-${pkgrel}" >&2
  exit 1
fi

arches=(x86_64 aarch64)

expected_assets() {
  local arch
  for arch in "${arches[@]}"; do
    printf '%s\n' \
      "${pkgname}-${arch}.db" \
      "${pkgname}-${arch}.files" \
      "${pkgname}-${pkgver}-${pkgrel}-${arch}.pkg.tar.zst"
  done
}

is_current_package() {
  local name=$1 arch
  for arch in "${arches[@]}"; do
    if [[ "$name" == "${pkgname}-${pkgver}-${pkgrel}-${arch}.pkg.tar.zst" ]]; then
      return 0
    fi
  done
  return 1
}

# Versioned package assets from this pkgname only. Database names and unrelated
# release assets do not match, so cleanup cannot delete them.
is_versioned_package_asset() {
  local name=$1 quoted=$pkgname
  quoted=${quoted//./\\.}
  quoted=${quoted//+/\\+}
  [[ "$name" =~ ^${quoted}-[0-9]+(\.[0-9]+)+-[0-9]+-(x86_64|aarch64)\.pkg\.tar\.zst$ ]]
}

self_test() {
  local name stale
  pkgname=antigravity-latest-bin
  pkgver=2.39.0
  pkgrel=1
  arches=(x86_64 aarch64)
  check() {
    local asset=$1 want_stale=$2
    stale=0
    if is_versioned_package_asset "$asset" && ! is_current_package "$asset"; then
      stale=1
    fi
    if [[ "$stale" != "$want_stale" ]]; then
      echo "self-test failed: ${asset} stale=${stale} want=${want_stale}" >&2
      exit 1
    fi
  }
  check "antigravity-latest-bin-2.38.0-1-x86_64.pkg.tar.zst" 1
  check "antigravity-latest-bin-2.39.0-2-aarch64.pkg.tar.zst" 1
  check "antigravity-latest-bin-2.39.0-1-x86_64.pkg.tar.zst" 0
  check "antigravity-latest-bin-2.39.0-1-aarch64.pkg.tar.zst" 0
  check "antigravity-latest-bin-x86_64.db" 0
  check "antigravity-latest-bin-x86_64.files" 0
  check "antigravity-latest-bin-aarch64.db" 0
  check "antigravity-latest-bin-aarch64.files" 0
  check "antigravity-latest-bin-2.39.0-1-x86_64.pkg.tar.zst.sig" 0
  check "antigravity-latest-bin-debug-2.39.0-1-x86_64.pkg.tar.zst" 0
  check "README.md" 0
  echo "publish-pacman-repo self-test ok"
}

if [[ "${1:-}" == "--self-test" ]]; then
  self_test
  exit 0
fi

assets_contain() {
  local have=$1 want=$2
  grep -Fxq -- "$want" <<< "$have"
}

release_has_current_assets() {
  local have=$1 want
  while IFS= read -r want; do
    assets_contain "$have" "$want" || return 1
  done < <(expected_assets)
}

fetch_asset_names() {
  gh release view "$tag" --repo "$GITHUB_REPOSITORY" --json assets --jq '.assets[].name'
}

upload_asset() {
  local file=$1 attempt
  for attempt in 1 2 3; do
    if gh release upload "$tag" "$file" --repo "$GITHUB_REPOSITORY" --clobber; then
      echo "已上传 $(basename "$file")"
      return 0
    fi
    echo "上传失败 (第 ${attempt}/3 次): $(basename "$file")" >&2
    if (( attempt < 3 )); then
      sleep $((attempt * 5))
    fi
  done
  return 1
}

delete_stale_packages() {
  local have=$1 name
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    if is_versioned_package_asset "$name" && ! is_current_package "$name"; then
      echo "删除旧软件包附件 ${name}"
      gh release delete-asset "$tag" "$name" --repo "$GITHUB_REPOSITORY" --yes
    fi
  done <<< "$have"
}

build_repository() {
  local out=$1
  local -a docker_env docker_vol
  if ! command -v docker >/dev/null 2>&1; then
    echo "错误: 构建 pacman 包需要 docker" >&2
    exit 1
  fi
  docker_env=(-e "HOST_UID=$(id -u)" -e "HOST_GID=$(id -g)")
  docker_vol=(-v "$repo_root:/src:ro" -v "$out:/out")
  if [[ -n "${PREFETCHED_SOURCES:-}" && -d "$PREFETCHED_SOURCES" ]]; then
    docker_vol+=(-v "$PREFETCHED_SOURCES:/prefetch:ro")
    docker_env+=(-e PREFETCHED_SOURCES=/prefetch)
  fi
  docker run --rm --entrypoint bash \
    "${docker_env[@]}" \
    "${docker_vol[@]}" \
    "$image" \
    /src/.github/scripts/build-pacman-repo.sh /src /out
}

release_notes() {
  cat <<EOF
pacman repository for ${pkgname} ${pkgver}-${pkgrel} (x86_64 and aarch64).

\`\`\`
Server = https://github.com/${GITHUB_REPOSITORY}/releases/download/${tag}
\`\`\`

Each architecture has its own database (\`${pkgname}-<arch>.db\` and \`${pkgname}-<arch>.files\`). Pacman appends those filenames, and the package filename, to the Server URL. Assets on this release are replaced in place. See the repository README for pacman.conf.
EOF
}

if [[ "${DRY_RUN:-false}" != "true" && -n "${GITHUB_REF:-}" && "$GITHUB_REF" != "refs/heads/master" ]]; then
  echo "跳过 pacman 仓库发布: 只在 master 上更新 Release，当前为 ${GITHUB_REF}"
  exit 0
fi

if [[ "${DRY_RUN:-false}" == "true" ]]; then
  out_dir=$(mktemp -d)
  build_repository "$out_dir"
  echo "DRY_RUN: 不创建或修改 Release ${tag}"
  echo "将上传:"
  find "$out_dir" -maxdepth 1 -type f -printf '  %f\n' | sort
  rm -rf "$out_dir"
  exit 0
fi

: "${GITHUB_REPOSITORY:?需要 GITHUB_REPOSITORY}"
: "${GH_TOKEN:?需要 GH_TOKEN}"

if [[ "$tag" != "repo" ]]; then
  echo "错误: 发布标签必须是 repo，当前为 ${tag}" >&2
  exit 1
fi

need_build=1
release_exists=0
asset_names=""
if asset_names=$(fetch_asset_names 2>/dev/null); then
  release_exists=1
  if [[ "${FORCE_PUBLISH:-false}" != "true" ]] && release_has_current_assets "$asset_names"; then
    need_build=0
  fi
fi

if (( need_build == 0 )); then
  echo "Release ${tag} 已包含 ${pkgname} ${pkgver}-${pkgrel} 的数据库和软件包，跳过构建"
  delete_stale_packages "$asset_names"
  exit 0
fi

out_dir=$(mktemp -d)
trap 'rm -rf "$out_dir"' EXIT
build_repository "$out_dir"

want=""
while IFS= read -r want; do
  if [[ ! -f "$out_dir/$want" || -L "$out_dir/$want" ]]; then
    echo "错误: 构建结果缺少普通文件 ${want}" >&2
    exit 1
  fi
done < <(expected_assets)

notes=$(release_notes)
title="pacman repository (${pkgname} ${pkgver}-${pkgrel})"
if (( release_exists == 0 )); then
  gh release create "$tag" \
    --repo "$GITHUB_REPOSITORY" \
    --target "${GITHUB_SHA:-master}" \
    --title "$title" \
    --notes "$notes" \
    --latest=false
else
  gh release edit "$tag" \
    --repo "$GITHUB_REPOSITORY" \
    --title "$title" \
    --notes "$notes"
fi

arch=""
for arch in "${arches[@]}"; do
  upload_asset "$out_dir/${pkgname}-${pkgver}-${pkgrel}-${arch}.pkg.tar.zst"
done
for arch in "${arches[@]}"; do
  upload_asset "$out_dir/${pkgname}-${arch}.db"
  upload_asset "$out_dir/${pkgname}-${arch}.files"
done

asset_names=$(fetch_asset_names)
if ! release_has_current_assets "$asset_names"; then
  echo "错误: 上传后 Release 仍缺少当前版本附件，未删除旧软件包" >&2
  exit 1
fi
delete_stale_packages "$asset_names"
echo "pacman 仓库已更新: ${pkgname} ${pkgver}-${pkgrel} -> ${GITHUB_REPOSITORY} release ${tag}"
