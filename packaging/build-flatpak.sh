#!/usr/bin/env bash
# Build target/flatpak/rustrdp-<version>-x86_64.flatpak (GNOME 50 runtime). Needs flatpak-builder and the
# flathub remote; the runtime, SDK and SDK extensions are installed per-user on first run.
# Install the bundle with `flatpak install --user rustrdp-*.flatpak`; the runtime comes from Flathub.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
. packaging/bump-version.sh
version=$(cargo pkgid -p rustrdp | sed 's/.*[#@]//')

out=target/flatpak
flatpak-builder --user --install-deps-from=flathub --force-clean --state-dir="$out/state" \
  --repo="$out/repo" "$out/build" packaging/com.briantafoya.rustrdp.yml
flatpak build-bundle --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo \
  "$out/repo" "$out/rustrdp-$version-x86_64.flatpak" com.briantafoya.rustrdp
ls -l "$out/rustrdp-$version-x86_64.flatpak"
