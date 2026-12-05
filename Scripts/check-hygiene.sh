#!/usr/bin/env bash
set -euo pipefail

MODE="${1:---staged}"

# Patterns assembled without literal matches so this script stays clean under self-scan.
FORBIDDEN_FILE_REGEX='(\.(p12|p8|pem|key|mobileprovision|provisionprofile|keystore|jks)$|(^|/)(\.env(\..+)?|AuthKey_[^/]+\.p8|developer_id\.[^/]+)$)'
BEGIN_PRIVATE_KEY='-----BEGIN [A-Z0-9 ]*''PRIVATE KEY-----'
BEGIN_CERTIFICATE='-----BEGIN ''CERTIFICATE-----'
GH_CLASSIC_TOKEN='gh''p_[A-Za-z0-9]{20,}'
GH_FINE_TOKEN='github_''pat_[A-Za-z0-9_]{20,}'
AWS_ACCESS_KEY='AK''IA[0-9A-Z]{16}'
LOCAL_MAC_PATH='/'$'Us''ers/[A-Za-z0-9._-]+/'
LOCAL_LINUX_PATH='/'$'ho''me/[A-Za-z0-9._-]+/'

CONTENT_REGEX="(${BEGIN_PRIVATE_KEY}|${BEGIN_CERTIFICATE}|${GH_CLASSIC_TOKEN}|${GH_FINE_TOKEN}|${AWS_ACCESS_KEY}|${LOCAL_MAC_PATH}|${LOCAL_LINUX_PATH})"

FAILED=0

check_filenames() {
  local file
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    if [[ "$file" =~ $FORBIDDEN_FILE_REGEX ]]; then
      echo "ERROR: Forbidden secret/certificate file detected: $file" >&2
      FAILED=1
    fi
  done
}

if [ "$MODE" = "--staged" ]; then
  check_filenames < <(git diff --cached --name-only --diff-filter=ACM)

  # Inspect only added lines in staged diff (excluding deleted lines and diff metadata).
  ADDED_LINES="$(git diff --cached -U0 --diff-filter=ACM -- . | grep -E '^\+[^+]' || true)"
  if [ -n "$ADDED_LINES" ]; then
    MATCHES="$(printf '%s\n' "$ADDED_LINES" | grep -nE "$CONTENT_REGEX" || true)"
    if [ -n "$MATCHES" ]; then
      echo "ERROR: Potential secret, private key, or hardcoded local path found in staged changes:" >&2
      printf '%s\n' "$MATCHES" >&2
      FAILED=1
    fi
  fi
elif [ "$MODE" = "--tracked" ]; then
  check_filenames < <(git ls-files)

  while IFS= read -r file; do
    [ -n "$file" ] || continue
    [ -f "$file" ] || continue
    if grep -nE "$CONTENT_REGEX" "$file" >/dev/null 2>&1; then
      echo "ERROR: Potential secret, private key, or hardcoded local path found in tracked file: $file" >&2
      grep -nE "$CONTENT_REGEX" "$file" >&2
      FAILED=1
    fi
  done < <(git ls-files)
else
  echo "Usage: $0 [--staged|--tracked]" >&2
  exit 2
fi

if [ "$FAILED" -ne 0 ]; then
  cat >&2 <<'EOF'

Blocked by repository hygiene check.
- Never commit .p12, .p8, private keys, certificates, or tokens.
- Never hardcode personal local paths; use $HOME, ~, or relative paths instead.
EOF
  exit 1
fi
