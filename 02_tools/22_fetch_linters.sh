#!/bin/sh
# 22_fetch_linters.sh — download pinned shellcheck and actionlint into tmp/linters.
#
# Usage: 02_tools/22_fetch_linters.sh [project_root]
# Inputs: 02_tools/01_tooling.env (SHELLCHECK_VERSION, ACTIONLINT_VERSION).
# Outputs: tmp/linters/ with runnable binaries; exits 0 when both are present.
#
# WC-009: the local check uses the same analyzers as the pipeline. A missing
# analyzer must not turn a skipped check into a pass (CP-021).
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=00_env.sh
. "$SCRIPT_DIR/00_env.sh"

ROOT="${1:-.}"
ROOT="$(CDPATH='' cd -- "$ROOT" && pwd)"
DEST="$ROOT/tmp/linters"
mkdir -p "$DEST"

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) os=windows ;;
  *) os=linux ;;
esac

die() {
  echo "ERROR: $*" >&2
  exit 1
}

fetch() {
  url="$1"
  dest="$2"
  name="$(basename "$dest")"
  if [ ! -f "$dest" ]; then
    echo "downloading: $name"
    curl -fsSL --retry 3 -o "$dest.part" "$url" || die "download failed: $url"
    mv "$dest.part" "$dest"
  fi
}

if [ "$os" = windows ]; then
  sc_archive="shellcheck-v${SHELLCHECK_VERSION}.zip"
  al_archive="actionlint_${ACTIONLINT_VERSION}_windows_amd64.zip"
else
  sc_archive="shellcheck-v${SHELLCHECK_VERSION}.linux.x86_64.tar.xz"
  al_archive="actionlint_${ACTIONLINT_VERSION}_linux_amd64.tar.gz"
fi

fetch "https://github.com/koalaman/shellcheck/releases/download/v${SHELLCHECK_VERSION}/${sc_archive}" \
  "$DEST/$sc_archive"
fetch "https://github.com/rhysd/actionlint/releases/download/v${ACTIONLINT_VERSION}/${al_archive}" \
  "$DEST/$al_archive"

if [ "$os" = windows ]; then
  command -v unzip >/dev/null 2>&1 || die "unzip is required"
  unzip -qo "$DEST/$sc_archive" -d "$DEST/shellcheck"
  unzip -qo "$DEST/$al_archive" -d "$DEST/actionlint"
else
  tar -xJf "$DEST/$sc_archive" -C "$DEST"
  tar -xzf "$DEST/$al_archive" -C "$DEST" actionlint
fi

echo "OK: linters in $DEST"
echo 'use: PATH="tmp/linters:tmp/linters/shellcheck:$PATH" actionlint'
