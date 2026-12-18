# Maintainer: DBeidachazi <a269502169@gmail.com>

pkgname=antigravity-latest-bin
pkgver=2.42.0
pkgrel=1
_build=6194469217894400
pkgdesc='Google Antigravity 2.0 multi-agent orchestration platform (Prebuilt binary)'
arch=('aarch64' 'x86_64')
url='https://antigravity.google/product/antigravity-2'
license=('LicenseRef-Google-Antigravity')
depends=(
    'alsa-lib'
    'at-spi2-core'
    'cairo'
    'dbus'
    'expat'
    'glib2'
    'glibc'
    'gtk3'
    'libcups'
    'libgcc'
    'libx11'
    'libxcb'
    'libxcomposite'
    'libxdamage'
    'libxext'
    'libxfixes'
    'libxkbcommon'
    'libxrandr'
    'mesa'
    'nspr'
    'nss'
    'pango'
    'systemd-libs'
)
provides=('antigravity')
conflicts=('antigravity' 'antigravity-bin')
options=('!strip' '!debug')
source=(
    'antigravity.desktop'
    'antigravity.png'
)
source_aarch64=("Antigravity-${pkgver}-${_build}-aarch64.tar.gz::https://storage.googleapis.com/antigravity-public/antigravity-hub/${pkgver}-${_build}/linux-arm/Antigravity.tar.gz")
source_x86_64=("Antigravity-${pkgver}-${_build}-x86_64.tar.gz::https://storage.googleapis.com/antigravity-public/antigravity-hub/${pkgver}-${_build}/linux-x64/Antigravity.tar.gz")
b2sums=('ec2c74f0e6f2458f2ef1c67b1321c058a3f7c422e364d8871a0a933220ec52ee5736e449cb797b6f135cff1f4adfe6f81e0fdbc76d3ec67c245aea002b8577d8'
        '772849ebf4574dccc7d2fc30751baed10b4a5d4091c524f3d69938192387693501c0c54ea5b43fa2ed382f70ecdff369a4c65ce3d0f778c68712fa0c2b5e84b8')
b2sums_aarch64=('91b43b4058cc430f1c33500009f15629788af8acfcbf8f9c6ac4f0e142357dfa117954072060cd03afa93046ba4685560a5a2d6f8fa70053c5eeccc7ae59a510')
b2sums_x86_64=('fd162d209d4586747d42874bd8d709914f26253ebc60e035e29ed91990e3532fd7bb13cb0f29b650872b5d54cda82adbc3e3bb2843b4813dac60034f1ec6749a')

package() {
    install -d "$pkgdir/opt"
    cp -a Antigravity-*/ "$pkgdir/opt/Antigravity"

    install -d "$pkgdir/usr/bin"
    # 2.42.0 renamed the launcher to antigravity-app. Older releases still
    # ship antigravity. /usr/bin/antigravity stays the stable command name.
    local launcher=""
    if [[ -f "$pkgdir/opt/Antigravity/antigravity-app" ]]; then
        launcher=antigravity-app
    elif [[ -f "$pkgdir/opt/Antigravity/antigravity" ]]; then
        launcher=antigravity
    fi
    if [[ -z "$launcher" || ! -x "$pkgdir/opt/Antigravity/$launcher" ]]; then
        echo "错误: 缺少可执行文件 /opt/Antigravity/antigravity-app 或 /opt/Antigravity/antigravity" >&2
        return 1
    fi
    ln -s "/opt/Antigravity/${launcher}" "$pkgdir/usr/bin/antigravity"

    install -d "$pkgdir/usr/share/licenses/$pkgname"
    ln -s /opt/Antigravity/LICENSE.electron.txt -t "$pkgdir/usr/share/licenses/$pkgname"
    ln -s /opt/Antigravity/LICENSES.chromium.html -t "$pkgdir/usr/share/licenses/$pkgname"

    install -Dm644 antigravity.desktop -t "$pkgdir/usr/share/applications"
    install -Dm644 antigravity.png -t "$pkgdir/usr/share/pixmaps"
}
