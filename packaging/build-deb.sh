#!/usr/bin/env bash
# Build target/deb/rustrdp_<version>_amd64.deb for Debian 13 (trixie) inside a debian:trixie container.
# Needs Docker. The vendored FreeRDP goes to a private prefix (/usr/lib/rustrdp) so it never clashes with
# Debian's libfreerdp3-3; the binary finds it through RUNPATH /usr/lib/rustrdp/lib.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

if [ "${1:-}" != "--inside" ]; then
  # Same bump as build-appimage.sh: every build gets its own version. NO_BUMP=1 rebuilds the current one.
  # ponytail: duplicated from build-appimage.sh; share it if a third packager appears.
  if [ -z "${NO_BUMP:-}" ]; then
    cur=$(sed -n 's/^version = "\([0-9]*\.[0-9]*\.[0-9]*\)"$/\1/p' Cargo.toml | head -1)
    [ -n "$cur" ] || { echo "no version in Cargo.toml" >&2; exit 1; }
    next="${cur%.*}.$((${cur##*.} + 1))"
    sed -i "0,/^version = \"$cur\"\$/s//version = \"$next\"/" Cargo.toml
    echo "version $cur -> $next"
  fi
  # --load: with a docker-container buildx builder the image would otherwise stay in the builder's cache.
  docker build --load -t rustrdp-deb -f packaging/Dockerfile.deb packaging/
  # Own target dir and CARGO_HOME: keeps trixie artifacts away from the host build, caches FreeRDP and crates.
  exec docker run --rm --user "$(id -u):$(id -g)" -v "$root:/src" -w /src \
    -e HOME=/tmp -e CARGO_TARGET_DIR=/src/target/deb-build -e CARGO_HOME=/src/target/deb-build/cargo-home \
    rustrdp-deb packaging/build-deb.sh --inside
fi

# --- inside the container ---
# The rpath goes on the binary only; the vendored libs already carry RUNPATH $ORIGIN/../lib, which
# resolves to their own directory. Absolute (not $ORIGIN) so ldd on /usr/bin/rustrdp reports it correctly.
fr=$(RUSTFLAGS='-C link-arg=-Wl,-rpath,/usr/lib/rustrdp/lib' cargo build --release -p rustrdp --message-format=json |
  jq -r 'select(.reason == "build-script-executed" and (.package_id | contains("freerdp-sys"))) | .out_dir' |
  tail -1)/lib
[ -f "$fr/libfreerdp3.so.3" ] || { echo "libfreerdp3.so.3 not found in $fr" >&2; exit 1; }
version=$(cargo pkgid -p rustrdp | sed 's/.*[#@]//')
maintainer=$(sed -n 's/^authors = \["\(.*\)"\]$/\1/p' Cargo.toml)

# dpkg-shlibdeps treats libraries under debian/<pkg>/ as part of the package, so stage there.
work=target/deb/work
pkg=$work/debian/rustrdp
rm -rf "$work"
mkdir -p "$pkg/DEBIAN" "$pkg/usr/bin" "$pkg/usr/lib/rustrdp/lib" \
  "$pkg/usr/share/applications" "$pkg/usr/share/icons/hicolor/scalable/apps"
cp "$CARGO_TARGET_DIR/release/rustrdp" "$pkg/usr/bin/"
for l in libfreerdp3 libfreerdp-client3 libwinpr3; do cp -a "$fr/$l.so.3" "$fr/$l.so.3".*.* "$pkg/usr/lib/rustrdp/lib/"; done
cp data/com.briantafoya.rustrdp.desktop "$pkg/usr/share/applications/"
cp data/com.briantafoya.rustrdp.svg "$pkg/usr/share/icons/hicolor/scalable/apps/"
strip --strip-unneeded "$pkg/usr/bin/rustrdp" "$pkg"/usr/lib/rustrdp/lib/*.so.3.*.*

printf 'Source: rustrdp\n\nPackage: rustrdp\nArchitecture: amd64\n' >"$work/debian/control"
deps=$(cd "$work" && dpkg-shlibdeps -O -ldebian/rustrdp/usr/lib/rustrdp/lib \
  debian/rustrdp/usr/bin/rustrdp debian/rustrdp/usr/lib/rustrdp/lib/*.so.3.*.* |
  sed -n 's/^shlibs:Depends=//p')
[ -n "$deps" ] || { echo "dpkg-shlibdeps gave no dependencies" >&2; exit 1; }

cat >"$pkg/DEBIAN/control" <<EOF
Package: rustrdp
Version: $version
Architecture: amd64
Maintainer: $maintainer
Depends: $deps, gnome-keyring
Section: net
Priority: optional
Description: RDP client with a connection manager
 GTK4/libadwaita remote desktop client built on a private copy of FreeRDP 3.33.
EOF

# Directories inherit setgid from the host checkout; dpkg-deb rejects that on DEBIAN/.
chmod -R u=rwX,go=rX,g-s "$pkg"
dpkg-deb --root-owner-group --build "$pkg" "target/deb/rustrdp_${version}_amd64.deb"
dpkg-deb -I "target/deb/rustrdp_${version}_amd64.deb"
