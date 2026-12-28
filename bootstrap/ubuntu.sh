#!/bin/sh
# Stream over SSH as a regular user. Only the optional apt step uses sudo.
set -eu
umask 022
die() { echo "infra: $*" >&2; exit 1; }
[ "$(id -u)" != 0 ] || die "Use a non-root account"
. /etc/os-release
[ "$ID:$VERSION_ID" = ubuntu:24.04 ] || die "Expected Ubuntu 24.04"
case "$(uname -m)" in
  aarch64|arm64) arch=arm64 ;;
  x86_64|amd64) arch=x64 ;;
  *) die "Unsupported Linux architecture" ;;
esac
action=$1
[ "$#" = 1 ] || [ "$2" = "linux-$arch" ] || die "Inventory expected $2, detected linux-$arch"
revision=f4fba6f49104d31a4a7bc1a323d421fa62e4b622
base="$HOME/.local/share/winlua"
release="$base/linux-$arch-3.1.3-$revision"
check() {
    test -x "$1/lua" && test -x "$1/xmake" &&
    (cd "$1" && sha256sum --check --quiet manifest.sha256) &&
    "$1/lua" -E -e 'assert(_VERSION == "Lua 5.5"); assert(21*2==42)' &&
    "$1/lua" -v && "$1/xmake" --version > /dev/null
}
echo "Target linux-$arch Ubuntu $VERSION_ID"
case "$action" in
  status) [ "$(readlink "$base/current")" = "$release/bin" ] && check "$base/current" || die "Missing or unhealthy release"; exit ;;
  bootstrap|bootstrap-apt) ;;
  *) die "Unknown action" ;;
esac
mkdir -p "$base"
exec 9>"$base/lock"
flock -n 9 || die "Bootstrap already running"
if [ -f "$release/bin/manifest.sha256" ]; then
    check "$release/bin" || die "Existing release failed integrity checks"
    echo "Reusing verified runtime"
else
    if [ "$action" = bootstrap-apt ]; then
        sudo -n apt-get -o Acquire::Retries=3 update </dev/null
        sudo -n env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
            ca-certificates curl git build-essential libreadline-dev unzip </dev/null
    fi
    for tool in curl sha256sum tar git make cc c++ unzip; do
        command -v "$tool" >/dev/null || die "Missing $tool, use bootstrap-apt"
    done
    tmp=$(mktemp -d "$base/.stage.XXXXXXXX")
    trap 'rm -rf -- "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM
    cd "$tmp"
    fetch() {
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 "$1" -o "$2" </dev/null
        echo "$3  $2" | sha256sum -c -
    }
    url=https://github.com/xmake-io/xmake/releases/download/v3.1.3
    mkdir -p "$release/tools/bin" "$release/bin"
    # The 3.1.3 x86_64 bundle needs newer glibc than Ubuntu 24.04.
    # Build the same verified source on both Ubuntu architectures.
    fetch "$url/xmake-v3.1.3.tar.gz" xmake.tar.gz b995cc16378bc826661537e1caed2d5b9c25d10581370e80086670b85d6b71ed
    tar -xzf xmake.tar.gz
    (cd xmake-3.1.3 && ./configure && make -j 4 && make install PREFIX="$release/tools") </dev/null
    fetch "https://raw.githubusercontent.com/WinLua/Packages/$revision/packages/w/winlua.core/xmake.lua" recipe.lua c6f6a4249bc8ebe2e8b314bbf8dec633a591623d62715404f3f335556a60085a
    export PATH="$release/tools/bin:$PATH" XMAKE_STATS=false
    export XMAKE_GLOBALDIR="$tmp/global" XMAKE_CONFIGDIR="$tmp/config"
    export XMAKE_PKG_INSTALLDIR="$tmp/packages" XMAKE_PKG_CACHEDIR="$tmp/cache"
    xmake lua private.xrepo install -y --includes="$tmp/recipe.lua" winlua.core </dev/null
    set -- "$tmp"/packages/w/winlua.core/5.5.1/*/bin/lua
    [ "$#" = 1 ] && [ -x "$1" ] || die "Expected a single Lua 5.5.1 executable"
    install -m 755 "$1" "$release/bin/lua"
    cp "$(dirname "$1")/../share/licenses/lua/readme.html" "$release/lua-license.html"
    ln -sfn ../tools/bin/xmake "$release/bin/xmake"
    printf '%s\n' '#!/bin/sh' 'exec "$(dirname "$0")/xmake" lua private.xrepo "$@"' > "$release/bin/xrepo"
    chmod 755 "$release/bin/xrepo"
    (cd "$release/bin" && sha256sum lua xmake xrepo > manifest.sha256)
    check "$release/bin" || die "Runtime smoke failed"
fi
ln -sfnT "$release/bin" "$base/current.next"
mv -Tf "$base/current.next" "$base/current"
echo "Ready: $base/current"
