#!/bin/bash
set -euo pipefail

VERSION=v1.4.0
ZIG=0.17.1
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$ROOT/Vendor"

if [ "$(cat "$VENDOR/.engine" 2>/dev/null || true)" = "$VERSION" ]; then
  echo "Engine $VERSION is ready"
  exit 0
fi

FREE=$(df -g / | awk 'NR==2 {print $4}')
if [ "$FREE" -lt 6 ]; then
  echo "Need 6 GB free, have $FREE GB" >&2
  exit 1
fi

TMP="${ENGINE_TMP:-$(mktemp -d "${TMPDIR:-/tmp}/sthmux-engine.XXXXXX")}"
mkdir -p "$TMP"
[ "${KEEP:-0}" = 1 ] || trap 'rm -rf "$TMP"' EXIT
echo "Working in $TMP"

if [ ! -x "$TMP/zig/zig" ]; then
  curl -fsSL https://ziglang.org/download/index.json -o "$TMP/index.json"
  URL=$(plutil -extract "${ZIG//./\\.}.aarch64-macos.tarball" raw -o - "$TMP/index.json")
  SUM=$(plutil -extract "${ZIG//./\\.}.aarch64-macos.shasum" raw -o - "$TMP/index.json")
  curl -fsSL "$URL" -o "$TMP/zig.tar.xz"
  echo "$SUM  $TMP/zig.tar.xz" | shasum -a 256 -c -
  mkdir -p "$TMP/zig"
  tar -xJf "$TMP/zig.tar.xz" -C "$TMP/zig" --strip-components 1
fi

if [ ! -d "$TMP/ghostty" ]; then
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$VERSION" \
    https://github.com/ghostty-org/ghostty.git "$TMP/ghostty"
fi

cd "$TMP/ghostty"
export ZIG_GLOBAL_CACHE_DIR="$TMP/global" ZIG_LOCAL_CACHE_DIR="$TMP/cache"
"$TMP/zig/zig" build -Doptimize=ReleaseFast -Demit-xcframework=true \
  -Dxcframework-target=native -Demit-macos-app=false -Demit-exe=false \
  -Dsentry=false -Di18n=false \
  --prefix "$TMP/out"

rm -rf "$VENDOR"
mkdir -p "$VENDOR/share"
cp -R macos/GhosttyKit.xcframework "$VENDOR/"
cp -R "$TMP/out/share/ghostty" "$TMP/out/share/terminfo" "$VENDOR/share/"
echo "$VERSION" > "$VENDOR/.engine"
du -sh "$VENDOR"
