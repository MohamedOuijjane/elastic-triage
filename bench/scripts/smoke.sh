#!/usr/bin/env bash
# Checks a deployed revision: readiness, then one ticket per category.
# Usage: bench/scripts/smoke.sh <base-url>
set -euo pipefail

base="${1:?base URL required}"
base="${base%/}"

curl -fsS --max-time 30 --retry 30 --retry-all-errors --retry-delay 2 "${base}/readyz" >/dev/null

check() {
  local expected="$1" subject="$2" body="$3" actual
  actual="$(curl -fsS "${base}/api/v1/tickets/classify" -H 'Content-Type: application/json' \
    -d "$(jq -cn --arg s "$subject" --arg b "$body" '{id: "smoke", subject: $s, body: $b}')" |
    jq -r .category)"
  if [[ "$actual" != "$expected" ]]; then
    echo "FAIL: expected ${expected}, got ${actual} for '${subject}'" >&2
    exit 1
  fi
  echo "ok ${expected}"
}

check SECURITY "Compte compromis" "Message de phishing reçu"
check BILLING "Facture en double" "J'ai été débité deux fois"
check TECHNICAL "Application" "Le bouton ne fonctionne pas"
check OTHER "Horaires" "Quand êtes-vous ouverts ?"
