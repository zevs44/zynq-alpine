#!/usr/bin/env bash
# storage_report.sh — суммарный объём артефактов Actions по репозиториям
# владельца. Только чтение: показывает, чем занята общая квота аккаунта
# (RT-004, RT-028, Q108). Запуск: bash scripts/storage_report.sh [владелец]
set -euo pipefail
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
owner="${1:-}"
if [ -z "$owner" ]; then
  owner="$(sed -n 's/^PROJECT_OWNER="\(.*\)"$/\1/p' "$SCRIPT_DIR/project.env")"
fi
: "${owner:?owner is not set in project.env or arguments}"
printf '%-32s %10s %14s\n' "repository" "artifacts" "bytes"
grand_count=0
grand_bytes=0
for repo in $(gh repo list "$owner" --limit 200 --json name --jq '.[].name'); do
  page=1
  count=0
  total=0
  while :; do
    url="repos/${owner}/${repo}/actions/artifacts?per_page=100&page=${page}"
    n="$(gh api "$url" --jq '.artifacts | length')"
    [ "$n" -gt 0 ] || break
    c="$(gh api "$url" --jq '[.artifacts[].size_in_bytes] | add // 0')"
    count=$((count + n))
    total=$((total + c))
    [ "$n" -eq 100 ] || break
    page=$((page + 1))
  done
  printf '%-32s %10d %14d\n' "$repo" "$count" "$total"
  grand_count=$((grand_count + count))
  grand_bytes=$((grand_bytes + total))
done
printf '%-32s %10d %14d\n' "total" "$grand_count" "$grand_bytes"
