#!/bin/sh
# 25_watch_upstream.sh — сверяет закреплённые исходники ядра с upstream.
#
# Usage: scripts/25_watch_upstream.sh [project_root]
# Inputs: scripts/01_sources.env и scripts/03_kernel.env через 00_env.sh;
#         scripts/20_build_kernel.sh (переменная KERNEL_VERSION).
# Checks: пакет linux-lts в aports ветки Alpine <ветка>-stable и патчи
#         Linux <major>.<minor>.y на kernel.org против пинов проекта.
# Exit codes: 0 — пины актуальны, 10 — есть новая версия, 1 — ошибка.
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=00_env.sh
. "$SCRIPT_DIR/00_env.sh"

ROOT="${1:-.}"
ROOT="$(CDPATH='' cd -- "$ROOT" && pwd)"
WORK="$ROOT/tmp/watch-upstream"
mkdir -p "$WORK"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

# 03_kernel.env подключает 00_env.sh (BL-016).
alpine_pinned="$KERNEL_PACKAGE_VERSION"

# Ветка aports того же выпуска Alpine: v3.25 -> 3.25-stable.
aports_branch="${ALPINE_BRANCH#v}-stable"
apkbuild_url="https://raw.githubusercontent.com/alpinelinux/aports/${aports_branch}/main/${KERNEL_PACKAGE}/APKBUILD"
curl -fsSL --retry 3 -o "$WORK/APKBUILD" "$apkbuild_url" || die "cannot fetch $apkbuild_url"
pkgver="$(sed -n 's/^pkgver=//p' "$WORK/APKBUILD" | head -n 1)"
pkgrel="$(sed -n 's/^pkgrel=//p' "$WORK/APKBUILD" | head -n 1)"
[ -n "$pkgver" ] || die "pkgver not found in $apkbuild_url"
[ -n "$pkgrel" ] || die "pkgrel not found in $apkbuild_url"
alpine_latest="${pkgver}-r${pkgrel}"

# 20_build_kernel.sh хранит пин исходников ядра; переменная читается по имени.
kernel_pinned="$(sed -n 's/^KERNEL_VERSION="\([^"]*\)"$/\1/p' "$ROOT/scripts/20_build_kernel.sh" | head -n 1)"
[ -n "$kernel_pinned" ] || die "KERNEL_VERSION not found in scripts/20_build_kernel.sh"
series="${kernel_pinned%.*}"
major="${series%%.*}"
index_url="https://cdn.kernel.org/pub/linux/kernel/v${major}.x/"
curl -fsSL --retry 3 -o "$WORK/index.html" "$index_url" || die "cannot fetch $index_url"
kernel_latest="$(grep -o "patch-${series}\.[0-9]*\.xz" "$WORK/index.html" \
  | sed 's/^patch-//; s/\.xz$//' \
  | sort -t. -k1,1n -k2,2n -k3,3n \
  | tail -n 1)"
[ -n "$kernel_latest" ] || die "no patch releases found for ${series}.y in $index_url"

status=0
echo "Alpine ${KERNEL_PACKAGE}: pinned ${alpine_pinned}, upstream ${alpine_latest} (${aports_branch})"
if [ "$alpine_pinned" != "$alpine_latest" ]; then
  echo "UPDATE: Alpine ${KERNEL_PACKAGE} ${alpine_latest} is available (pinned ${alpine_pinned})"
  status=10
fi
echo "Linux kernel: pinned ${kernel_pinned}, upstream ${kernel_latest} (${series}.y)"
if [ "$kernel_pinned" != "$kernel_latest" ]; then
  echo "UPDATE: Linux ${kernel_latest} is available (pinned ${kernel_pinned})"
  status=10
fi
if [ "$status" -eq 0 ]; then
  echo "OK: kernel sources are up to date"
fi
exit "$status"
