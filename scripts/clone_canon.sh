#!/bin/sh
# clone_canon.sh — клонирует Канон закреплённой версии в .standards с повторами (SS-025, WF-024, WF-026).
# Запуск: scripts/clone_canon.sh [project_root]
# Переменные окружения: STANDARDS_REPO и STANDARDS_REF (переменные репозитория),
# TOKEN — необязательный секрет для приватного Канона.
# Сообщения печатаются по-английски (WC-006); комментарии — на языке проекта.

set -eu

ROOT="${1:-.}"
ref="${STANDARDS_REF:-}"
if [ -z "$ref" ]; then
  echo "ERROR: the Canon ref is empty (SS-025)" >&2
  exit 1
fi
if [ -z "${STANDARDS_REPO:-}" ]; then
  echo "ERROR: repository variable STANDARDS_REPO is not set" >&2
  exit 1
fi
if [ -n "${TOKEN:-}" ]; then
  url="https://x-access-token:${TOKEN}@github.com/${STANDARDS_REPO}.git"
else
  url="https://github.com/${STANDARDS_REPO}.git"
fi

gh_retry() {
  attempt=1
  while [ "$attempt" -le 3 ]; do
    err="$(mktemp)"
    if "$@" 2>"$err"; then rm -f "$err"; return 0; fi
    if ! grep -Eq "no route to host|Could not resolve host|Couldn't connect|Connection (refused|reset)|timed out|Temporary failure in name resolution|HTTP 5[0-9][0-9]|HTTP 429|rate limit" "$err"; then
      cat "$err" >&2; rm -f "$err"; return 1
    fi
    cat "$err" >&2; rm -f "$err"
    if [ "$attempt" -ge 3 ]; then
      echo "ERROR: gh failed after 3 attempts (WF-026): $*" >&2
      return 1
    fi
    echo "retry $attempt/3" >&2; sleep 2; attempt=$(( attempt + 1 ))
  done
}

rm -rf "${ROOT%/}/.standards"
gh_retry git clone --depth 1 --branch "$ref" "$url" "${ROOT%/}/.standards"
echo "OK: Canon ${STANDARDS_REPO}@${ref} cloned"
