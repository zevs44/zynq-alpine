#!/usr/bin/env bash
# 22_prune_artifacts.sh — prune large run artifacts that are no longer needed.
# RT-006: intermediate build artifacts are removed after release; the last
# successful build and the release source stay. RT-019: a kernel Component is
# published as a Release asset, so its run artifact is not kept for long-term
# storage. Small check reports (*-reports-*) are always kept for diagnosis.
# Legacy names from the first pipeline runs — kernel-<sha>, sd-<sha> — are
# pruned too: they are superseded intermediate builds.
#
# Usage: 22_prune_artifacts.sh [--apply]
#   default  dry run: print what would be deleted
#   --apply  delete selected artifacts
#
# The last successful product image is read from .standards.state
# (build.last.artifact); it is never deleted.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

MODE="${1:-}"
case "$MODE" in
  ""|"--apply") ;;
  *)
    echo "ERROR: unknown option: $MODE (use --apply)" >&2
    exit 2
    ;;
esac

command -v gh >/dev/null 2>&1 || { echo "ERROR: gh is not installed" >&2; exit 2; }

REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
KEEP_IMAGE="$(node -e "const fs=require('fs');const s=JSON.parse(fs.readFileSync('.standards.state','utf8'));process.stdout.write((s.build&&s.build.last&&s.build.last.artifact)||'')")"
if [ -z "$KEEP_IMAGE" ]; then
  echo "ERROR: build.last.artifact is not set in .standards.state" >&2
  exit 2
fi
echo "repository: $REPO"
echo "keep last image: $KEEP_IMAGE"

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

gh api --paginate "repos/$REPO/actions/artifacts?per_page=100" \
  --jq '.artifacts[] | select(.expired == false) | [.id, .name, .size_in_bytes] | @tsv' > "$tmp"

count=0
freed=0
while IFS=$'\t' read -r id name size; do
  [ -n "$id" ] || continue
  case "$name" in
    *-reports-*) continue ;;
    component-kernel-*) ;;
    kernel-custom-*) ;;
    kernel-*) ;;
    rootfs-*) ;;
    sd-*) ;;
    sdcard-alpine-*)
      if [ "$name" = "$KEEP_IMAGE" ]; then
        continue
      fi
      ;;
    *) continue ;;
  esac
  count=$((count + 1))
  freed=$((freed + size))
  if [ "$MODE" = "--apply" ]; then
    gh api -X DELETE "repos/$REPO/actions/artifacts/$id"
    echo "deleted  $id  $name"
  else
    echo "DRY-RUN  $id  $name  ${size} bytes"
  fi
done < "$tmp"

echo "artifacts selected: $count, bytes: $freed"
if [ "$MODE" != "--apply" ]; then
  echo "dry run only; rerun with --apply to delete"
fi
