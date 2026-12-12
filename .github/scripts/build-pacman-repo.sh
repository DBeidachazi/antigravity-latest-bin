#!/usr/bin/env bash
# Build antigravity-latest-bin for x86_64 and aarch64 and write a pacman
# repository layout for GitHub Releases.
#
# repo-add stores one entry per package name, so each architecture gets its
# own database. repo-add also leaves "<repo>.db" and "<repo>.files" as
# symlinks; this script copies the gzip archives to regular files with those
# names, because GitHub Release assets cannot be symlinks and pacman requests
# exactly "<repo>.db" and "<repo>.files".
#
# Usage: build-pacman-repo.sh <repo-root> <output-dir>
# Optional env:
#   PREFETCHED_SOURCES  directory of upstream tarballs named as in the PKGBUILD
#   HOST_UID HOST_GID   chown the output to this user when running as root

set -euo pipefail

if (( $# != 2 )); then
  echo "用法: $0 <仓库根目录> <输出目录>" >&2
  exit 2
fi

repo_root=$(cd "$1" && pwd)
mkdir -p "$2"
out_dir=$(cd "$2" && pwd)
pkgbuild="$repo_root/PKGBUILD"

if [[ ! -f "$pkgbuild" || ! -f "$repo_root/antigravity.desktop" || ! -f "$repo_root/antigravity.png" ]]; then
  echo "错误: 仓库根目录缺少 PKGBUILD、antigravity.desktop 或 antigravity.png" >&2
  exit 1
fi

pkgname=$(sed -n 's/^pkgname=//p' "$pkgbuild")
pkgver=$(sed -n 's/^pkgver=//p' "$pkgbuild")
pkgrel=$(sed -n 's/^pkgrel=//p' "$pkgbuild")
build_id=$(sed -n 's/^_build=//p' "$pkgbuild")

if [[ ! "$pkgname" =~ ^[a-z0-9@._+-]+$ || \
      ! "$pkgver" =~ ^[0-9]+(\.[0-9]+)+$ || \
      ! "$pkgrel" =~ ^[0-9]+$ || \
      ! "$build_id" =~ ^[0-9]+$ ]]; then
  echo "错误: PKGBUILD 的 pkgname/pkgver/pkgrel/_build 无效: ${pkgname}-${pkgver}-${pkgrel} (${build_id})" >&2
  exit 1
fi

for required_arch in x86_64 aarch64; do
  if ! grep -Eq "^arch=\(.*'${required_arch}'.*\)" "$pkgbuild"; then
    echo "错误: PKGBUILD 未声明架构 ${required_arch}" >&2
    exit 1
  fi
done

arches=(x86_64 aarch64)

if (( EUID == 0 )); then
  if ! id builder >/dev/null 2>&1; then
    useradd --create-home --shell /bin/bash builder
  fi
  builder_home=$(getent passwd builder | cut -d: -f6)
  as_builder() {
    runuser -u builder -- env \
      HOME="$builder_home" \
      PATH="/usr/local/sbin:/usr/sbin:/usr/local/bin:/usr/bin:/bin" \
      "$@"
  }
else
  as_builder() {
    "$@"
  }
fi

read_desc_field() {
  local file=$1 field=$2
  awk -v field="$field" '
    $0 == "%" field "%" { getline; print; exit }
  ' "$file"
}

materialize_db() {
  local link=$1 dest=$2 canonical=$3
  if [[ ! -e "$link" || ! -f "$canonical" ]]; then
    echo "错误: 缺少数据库文件 $link 或 $canonical" >&2
    exit 1
  fi
  cp -L "$link" "$dest"
  if [[ -L "$dest" || ! -f "$dest" ]]; then
    echo "错误: $dest 必须是普通文件，不能是符号链接" >&2
    exit 1
  fi
  if ! cmp -s "$dest" "$canonical"; then
    echo "错误: $dest 与 ${canonical} 内容不一致" >&2
    exit 1
  fi
  chmod 644 "$dest"
}

verify_database() {
  local db=$1 expect_arch=$2 expect_file=$3
  local magic tmp desc_count desc got_arch got_file got_name

  magic=$(od -An -tx1 -N2 "$db" | tr -d ' \n')
  if [[ "$magic" != "1f8b" ]]; then
    echo "错误: $db 不是 gzip 压缩包 (magic=${magic})，pacman 无法按 .db 读取" >&2
    exit 1
  fi

  tmp=$(mktemp -d)
  bsdtar -xf "$db" -C "$tmp"
  desc_count=$(find "$tmp" -type f -name desc | wc -l)
  if [[ "$desc_count" -ne 1 ]]; then
    echo "错误: $db 应只包含 1 个软件包，实际 ${desc_count}" >&2
    exit 1
  fi
  desc=$(find "$tmp" -type f -name desc -print -quit)
  got_arch=$(read_desc_field "$desc" ARCH)
  got_file=$(read_desc_field "$desc" FILENAME)
  got_name=$(read_desc_field "$desc" NAME)
  rm -rf "$tmp"

  if [[ "$got_name" != "$pkgname" || "$got_arch" != "$expect_arch" || "$got_file" != "$expect_file" ]]; then
    echo "错误: $db 元数据为 name=${got_name} arch=${got_arch} file=${got_file}" >&2
    echo "期望 name=${pkgname} arch=${expect_arch} file=${expect_file}" >&2
    exit 1
  fi
}

add_database() {
  local arch=$1 pkgfile=$2
  local repo_name="${pkgname}-${arch}"
  local dbdir pkgbase
  dbdir=$(mktemp -d)
  pkgbase=$(basename "$pkgfile")
  cp -a "$pkgfile" "$dbdir/$pkgbase"
  (
    cd "$dbdir"
    repo-add --nocolor "${repo_name}.db.tar.gz" "$pkgbase"
  )
  materialize_db "$dbdir/${repo_name}.db" "$out_dir/${repo_name}.db" "$dbdir/${repo_name}.db.tar.gz"
  materialize_db "$dbdir/${repo_name}.files" "$out_dir/${repo_name}.files" "$dbdir/${repo_name}.files.tar.gz"
  verify_database "$out_dir/${repo_name}.db" "$arch" "$pkgbase"
  verify_database "$out_dir/${repo_name}.files" "$arch" "$pkgbase"
  rm -rf "$dbdir"
}

build_one() {
  local arch=$1
  local work pkgdest cfg prefetched expected pkgfile magic
  work=$(mktemp -d)
  pkgdest="$work/pkgdest"
  cfg="$work/makepkg.conf"
  mkdir -p "$pkgdest"
  cp "$pkgbuild" "$repo_root/antigravity.desktop" "$repo_root/antigravity.png" "$work/"

  cp /etc/makepkg.conf "$cfg"
  cat >> "$cfg" <<EOF
CARCH='${arch}'
PKGEXT='.pkg.tar.zst'
PKGDEST='${pkgdest}'
PACKAGER='GitHub Actions <actions@github.com>'
EOF

  prefetched="Antigravity-${pkgver}-${build_id}-${arch}.tar.gz"
  if [[ -n "${PREFETCHED_SOURCES:-}" && -f "${PREFETCHED_SOURCES}/${prefetched}" ]]; then
    cp -a "${PREFETCHED_SOURCES}/${prefetched}" "$work/${prefetched}"
    echo "使用已下载的源码包 ${prefetched}"
  fi

  if (( EUID == 0 )); then
    chown -R builder:builder "$work"
  fi

  echo "=== 构建 ${pkgname}-${pkgver}-${pkgrel} (${arch}) ==="
  (
    cd "$work"
    as_builder makepkg --noconfirm --nodeps --ignorearch --force --config "$cfg"
  )

  expected="${pkgname}-${pkgver}-${pkgrel}-${arch}.pkg.tar.zst"
  pkgfile="$pkgdest/$expected"
  mapfile -t built < <(find "$pkgdest" -maxdepth 1 -type f -printf '%f\n' | sort)
  if (( ${#built[@]} != 1 )) || [[ "${built[0]}" != "$expected" ]]; then
    echo "错误: 构建产物应为 ${expected}" >&2
    printf '  %s\n' "${built[@]}" >&2 || true
    exit 1
  fi
  magic=$(od -An -tx1 -N4 "$pkgfile" | tr -d ' \n')
  if [[ "$magic" != "28b52ffd" ]]; then
    echo "错误: ${expected} 不是 zstd 压缩的 pacman 包 (magic=${magic})" >&2
    exit 1
  fi

  cp -a "$pkgfile" "$out_dir/$expected"
  chmod 644 "$out_dir/$expected"
  add_database "$arch" "$out_dir/$expected"
  rm -rf "$work"
}

sandbox_directive() {
  local probe
  probe=$(mktemp)
  printf '[options]\nArchitecture = x86_64\nDisableSandbox\nSigLevel = Never\n' > "$probe"
  if pacman-conf --config "$probe" >/dev/null 2>&1; then
    rm -f "$probe"
    printf 'DisableSandbox\n'
    return 0
  fi
  rm -f "$probe"
}

pacman_sync_and_print() {
  local arch=$1 repo_arch=$2
  local root conf url expect sandbox
  root=$(mktemp -d)
  conf="$root/pacman.conf"
  sandbox=$(sandbox_directive || true)
  mkdir -p "$root/db" "$root/cache"
  cat > "$conf" <<EOF
[options]
Architecture = ${arch}
SigLevel = Never
LocalFileSigLevel = Never
${sandbox}
[${pkgname}-${repo_arch}]
SigLevel = Never
Server = file://${out_dir}
EOF
  pacman --config "$conf" --dbpath "$root/db" --root "$root" \
    --cachedir "$root/cache" --logfile "$root/pacman.log" --noconfirm -Sy
  pacman --config "$conf" --dbpath "$root/db" --root "$root" \
    --cachedir "$root/cache" --logfile "$root/pacman.log" --noconfirm -Fy
  if [[ "$arch" == "$repo_arch" ]]; then
    url=$(pacman --config "$conf" --dbpath "$root/db" --root "$root" \
      --cachedir "$root/cache" --logfile "$root/pacman.log" --noconfirm -Spdd "$pkgname")
    expect="file://${out_dir}/${pkgname}-${pkgver}-${pkgrel}-${arch}.pkg.tar.zst"
    if [[ "$url" != "$expect" ]]; then
      printf '错误: pacman (%s) 将请求 %q\n期望 %q\n' "$arch" "$url" "$expect" >&2
      exit 1
    fi
    echo "pacman Architecture=${arch} 安装地址: ${url}"
  else
    local err
    err=$(mktemp)
    if pacman --config "$conf" --dbpath "$root/db" --root "$root" \
      --cachedir "$root/cache" --logfile "$root/pacman.log" --noconfirm -Spdd "$pkgname" \
      >"$err" 2>&1; then
      echo "错误: Architecture=${arch} 不应从 ${repo_arch} 数据库安装 ${pkgname}" >&2
      cat "$err" >&2
      exit 1
    fi
    if ! grep -q 'architecture' "$err"; then
      echo "错误: Architecture=${arch} 拒绝 ${repo_arch} 软件包的原因不是架构不匹配" >&2
      cat "$err" >&2
      exit 1
    fi
    rm -f "$err"
    echo "pacman Architecture=${arch} 已拒绝 ${repo_arch} 数据库中的软件包"
  fi
  rm -rf "$root"
}

assert_output_names() {
  local actual expected name
  if find "$out_dir" -maxdepth 1 -type l -print -quit | grep -q .; then
    echo "错误: 输出目录包含符号链接，GitHub Release 不能保存 pacman 所需的链接" >&2
    exit 1
  fi
  actual=$(find "$out_dir" -maxdepth 1 -type f -printf '%f\n' | sort)
  expected=$(
    for arch in "${arches[@]}"; do
      printf '%s\n' \
        "${pkgname}-${arch}.db" \
        "${pkgname}-${arch}.files" \
        "${pkgname}-${pkgver}-${pkgrel}-${arch}.pkg.tar.zst"
    done | sort
  )
  if [[ "$actual" != "$expected" ]]; then
    echo "错误: 输出文件与 pacman 会请求的文件名不一致" >&2
    echo "实际:" >&2
    printf '%s\n' "$actual" >&2
    echo "期望:" >&2
    printf '%s\n' "$expected" >&2
    exit 1
  fi
  while IFS= read -r name; do
    if [[ -L "$out_dir/$name" ]]; then
      echo "错误: $name 仍是符号链接" >&2
      exit 1
    fi
  done <<< "$actual"
  echo "pacman 仓库文件:"
  printf '%s\n' "$actual" | sed 's/^/  /'
}

for arch in "${arches[@]}"; do
  build_one "$arch"
done

assert_output_names
for arch in "${arches[@]}"; do
  pacman_sync_and_print "$arch" "$arch"
done
pacman_sync_and_print x86_64 aarch64

if [[ -n "${HOST_UID:-}" && -n "${HOST_GID:-}" && "$HOST_UID" =~ ^[0-9]+$ && "$HOST_GID" =~ ^[0-9]+$ ]]; then
  chown -R "${HOST_UID}:${HOST_GID}" "$out_dir"
fi

echo "已生成 ${pkgname} ${pkgver}-${pkgrel} 的 pacman 仓库文件到 ${out_dir}"
