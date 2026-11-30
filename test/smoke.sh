#!/usr/bin/env bash
# Smoke test: `ranch doctor`, then one chat request through the router to a
# role (default: harness.model from ranch.conf). Loads the model if needed.
# Usage: test/smoke.sh [role]
set -euo pipefail
ranch="$(cd "$(dirname "$0")/.." && pwd)/bin/ranch"

echo "== ranch doctor"
"$ranch" doctor

url=$("$ranch" ps --json | jq -r .router.url)
role=${1:-$(awk -F= '/^[[:space:]]*harness\.model[[:space:]]*=/ { gsub(/[[:space:]]/, "", $2); print $2 }' \
  "$(dirname "$ranch")/../config/ranch.conf")}
role=${role:-coder}

echo "== chat request to role '$role' via $url (first one includes the model load)"
t0=$(date +%s)
resp=$(curl -sS -m 900 -H 'Content-Type: application/json' "$url/v1/chat/completions" -d "$(jq -nc --arg m "$role" '{
  model: $m, max_tokens: 400,
  messages: [{role: "user", content: "Reply with exactly the word: pong"}]}')")
t1=$(date +%s)

answer=$(jq -r '.choices[0].message.content // empty' <<<"$resp")
served=$(jq -r '.model // empty' <<<"$resp")
if [ -z "$answer" ]; then
  echo "FAIL: no answer. Response:" >&2
  echo "$resp" >&2
  exit 1
fi
echo "model=$served answer=$(printf '%s' "$answer" | tr '\n' ' ' | cut -c1-80) ($((t1 - t0))s)"
case $answer in *[Pp]ong*) echo "PASS" ;; *) echo "FAIL: expected 'pong'" >&2; exit 1 ;; esac
