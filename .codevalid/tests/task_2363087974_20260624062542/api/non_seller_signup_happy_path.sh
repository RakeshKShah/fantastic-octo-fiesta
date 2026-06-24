#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
EMAIL="buyer1-${CASE_SUFFIX}@example.com"
RESPONSE_FILE="/tmp/non_seller_signup_happy_path_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/non_seller_signup_happy_path_${CASE_SUFFIX}.status"
cleanup_files() { rm -f "$RESPONSE_FILE" "$STATUS_FILE"; }
trap cleanup_files EXIT

# Given
psql "$DATABASE_URL" -c "DELETE FROM seller_profiles WHERE user_id IN (SELECT id FROM users WHERE email = '${EMAIL}');" >/dev/null
psql "$DATABASE_URL" -c "DELETE FROM users WHERE email = '${EMAIL}';" >/dev/null

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' \
  -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${EMAIL}\",\"password\":\"BuyerPass!99\",\"role\":\"BUYER\"}" > "$STATUS_FILE"

# Then
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "201" ]
grep -Eq '"token"[[:space:]]*:[[:space:]]*"[^"]+"' "$RESPONSE_FILE"
grep -F '"email":"'"${EMAIL}"'"' "$RESPONSE_FILE" >/dev/null
grep -F '"role":"BUYER"' "$RESPONSE_FILE" >/dev/null
grep -F '"status":"ACTIVE"' "$RESPONSE_FILE" >/dev/null
grep -F '"sellerProfile":null' "$RESPONSE_FILE" >/dev/null
DB_ROW="$(psql "$DATABASE_URL" -t -A -F '|' -c "SELECT u.email, u.role, u.status, COUNT(sp.id) FROM users u LEFT JOIN seller_profiles sp ON sp.user_id = u.id WHERE u.email = '${EMAIL}' GROUP BY u.email, u.role, u.status;")"
[ "$DB_ROW" = "${EMAIL}|BUYER|ACTIVE|0" ]

echo "CODEVALID_TEST_ASSERTION_OK:non_seller_signup_happy_path"

# Cleanup
psql "$DATABASE_URL" -c "DELETE FROM users WHERE email = '${EMAIL}';" >/dev/null
