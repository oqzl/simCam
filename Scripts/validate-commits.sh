#!/usr/bin/env bash
set -euo pipefail

PATTERN='^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\([a-z0-9._/-]+\))?!?: [^ ].{0,71}$'

usage() {
  echo "Usage:" >&2
  echo "  $0 --file <commit-msg-file>" >&2
  echo "  $0 --range <git-rev-range>" >&2
  echo "  $0 --subject <commit-subject>" >&2
  exit 2
}

validate_subject() {
  local subject="$1"
  local ref="${2:-commit}"

  # Allow Git-generated revert headers like: Revert "feat: ..."
  if [[ "$subject" =~ ^Revert\ \" ]]; then
    return 0
  fi

  if [[ ! "$subject" =~ $PATTERN ]]; then
    cat >&2 <<EOF
ERROR: Invalid commit message (${ref}):
  ${subject}

Expected Conventional Commits format:
  <type>[optional (scope)][!]: <description>

Allowed types:
  feat, fix, docs, style, refactor, perf, test, build, ci, chore, revert

Examples:
  feat(capture): select Continuity Camera without built-in fallback
  fix(simulator): unset launchctl env vars on disconnect
  chore(ci): verify macOS 15 build and app bundle
EOF
    return 1
  fi
}

[ $# -ge 2 ] || usage

case "$1" in
  --file)
    MSG_FILE="$2"
    [ -f "$MSG_FILE" ] || { echo "ERROR: Commit message file not found: $MSG_FILE" >&2; exit 2; }
    SUBJECT="$(grep -vE '^[[:space:]]*#' "$MSG_FILE" | head -n 1 | tr -d '\r')"
    validate_subject "$SUBJECT" "$MSG_FILE"
    ;;
  --subject)
    validate_subject "$2" "subject"
    ;;
  --range)
    RANGE="$2"
    FAILED=0
    COUNT=0
    while IFS=$'\t' read -r sha subject; do
      [ -n "$sha" ] || continue
      COUNT=$((COUNT + 1))
      if ! validate_subject "$subject" "${sha:0:7}"; then
        FAILED=1
      fi
    done < <(git log --no-merges --format=$'%H\t%s' "$RANGE")
    if [ "$FAILED" -ne 0 ]; then
      exit 1
    fi
    echo "Validated ${COUNT} commit(s) in range ${RANGE}."
    ;;
  *)
    usage
    ;;
esac
