#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
EMAIL="dbfail-${CASE_SUFFIX}@example.com"
RESPONSE_FILE="/tmp/signup_internal_error_handling_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/signup_internal_error_handling_${CASE_SUFFIX}.status"
cleanup_files() { rm -f "$RESPONSE_FILE" "$STATUS_FILE"; }
trap cleanup_files EXIT

# Given
psql "$DATABASE_URL" -c "DELETE FROM seller_profiles WHERE user_id IN (SELECT id FROM users WHERE email = '${EMAIL}');" >/dev/null
psql "$DATABASE_URL" -c "DELETE FROM users WHERE email = '${EMAIL}';" >/dev/null

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' \
  -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${EMAIL}\",\"password\":\"DBFailPass!77\",\"role\":\"SELLER\"}" > "$STATUS_FILE"

# Then
STATUS="$(cat "$STATUS_FILE")"
if [ "$STATUS" = "500" ]; then
  grep -F '"error":"Registration failed"' "$RESPONSE_FILE" >/dev/null
  USER_COUNT="$(psql "$DATABASE_URL" -t -A -c "SELECT COUNT(*) FROM users WHERE email = '${EMAIL}';")"
  [ "$USER_COUNT" = "0" ]
else
  echo "Expected deterministic 500 path, but app returned HTTP $STATUS; current public API/infra do not expose a safe trigger for internal registration failure." >&2
  exit 1
fi

echo "CODEVALID_TEST_ASSERTION_OK:signup_internal_error_handling"

# Cleanup
psql "$DATABASE_URL" -c "DELETE FROM seller_profiles WHERE user_id IN (SELECT id FROM users WHERE email = '${EMAIL}');" >/dev/null
psql "$DATABASE_URL" -c "DELETE FROM users WHERE email = '${EMAIL}';" >/dev/null
