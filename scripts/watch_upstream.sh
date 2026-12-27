#!/bin/sh
# watch_upstream.sh — сверяет закреплённые исходники ядра с upstream.
#
# Usage: scripts/watch_upstream.sh [project_root]
# Inputs: scripts/sources.env и scripts/kernel.env через env.sh.
# Checks: пакет linux-lts в aports ветки Alpine <ветка>-stable и патчи
#         Linux <major>.<minor>.y на kernel.org против пинов kernel.env.
# Exit codes: 0 — пины актуальны, 10 — есть новая версия, 1 — ошибка.
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
ROOT="$(CDPATH='' cd -- "$ROOT" && pwd)"
WORK="$ROOT/tmp/watch-upstream"
mkdir -p "$WORK"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

# kernel.env подключает env.sh (BL-016).
alpine_pinned="$KERNEL_PACKAGE_VERSION"

# Ветка aports того же выпуска Alpine задана в sources.env.
apkbuild_url="https://raw.githubusercontent.com/alpinelinux/aports/${ALPINE_APORTS_BRANCH}/main/${KERNEL_PACKAGE}/APKBUILD"
curl -fsSL --retry 3 -o "$WORK/APKBUILD" "$apkbuild_url" || die "cannot fetch $apkbuild_url"
pkgver="$(sed -n 's/^pkgver=//p' "$WORK/APKBUILD" | head -n 1)"
pkgrel="$(sed -n 's/^pkgrel=//p' "$WORK/APKBUILD" | head -n 1)"
[ -n "$pkgver" ] || die "pkgver not found in $apkbuild_url"
[ -n "$pkgrel" ] || die "pkgrel not found in $apkbuild_url"
alpine_latest="${pkgver}-r${pkgrel}"

kernel_pinned="$KERNEL_SOURCE_VERSION"
series="$KERNEL_SOURCE_SERIES"
major="$KERNEL_SOURCE_MAJOR"
index_url="https://cdn.kernel.org/pub/linux/kernel/v${major}.x/"
curl -fsSL --retry 3 -o "$WORK/index.html" "$index_url" || die "cannot fetch $index_url"
kernel_latest="$(grep -o "patch-${series}\.[0-9]*\.xz" "$WORK/index.html" \
  | sed 's/^patch-//; s/\.xz$//' \
  | sort -t. -k1,1n -k2,2n -k3,3n \
  | tail -n 1)"
[ -n "$kernel_latest" ] || die "no patch releases found for ${series}.y in $index_url"

status=0
echo "WATCH_OBJECT: upstream|${KERNEL_PACKAGE}|${alpine_pinned}|${alpine_latest}|${apkbuild_url}"
echo "WATCH_OBJECT: upstream|linux-${series}.y|${kernel_pinned}|${kernel_latest}|${index_url}"
echo "Alpine ${KERNEL_PACKAGE}: pinned ${alpine_pinned}, upstream ${alpine_latest} (${ALPINE_APORTS_BRANCH})"
if [ "$alpine_pinned" != "$alpine_latest" ]; then
  echo "UPDATE: Alpine ${KERNEL_PACKAGE} ${alpine_latest} is available (pinned ${alpine_pinned})"
  echo "UPDATE_OBJECT: upstream|${KERNEL_PACKAGE}|${alpine_pinned}|${alpine_latest}|${apkbuild_url}"
  status=10
fi
echo "Linux kernel: pinned ${kernel_pinned}, upstream ${kernel_latest} (${series}.y)"
if [ "$kernel_pinned" != "$kernel_latest" ]; then
  echo "UPDATE: Linux ${kernel_latest} is available (pinned ${kernel_pinned})"
  echo "UPDATE_OBJECT: upstream|linux-${series}.y|${kernel_pinned}|${kernel_latest}|${index_url}"
  status=10
fi
if [ "$status" -eq 0 ]; then
  echo "OK: kernel sources are up to date"
fi
exit "$status"
