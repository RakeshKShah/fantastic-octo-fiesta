#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
EMAIL="seller2-${CASE_SUFFIX}@example.com"
STORE_NAME="Eco Goods ${CASE_SUFFIX}"
BIO="Sustainable products for all ${CASE_SUFFIX}."
RESPONSE_FILE="/tmp/seller_signup_with_optional_fields_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/seller_signup_with_optional_fields_${CASE_SUFFIX}.status"
cleanup_files() { rm -f "$RESPONSE_FILE" "$STATUS_FILE"; }
trap cleanup_files EXIT

# Given
psql "$DATABASE_URL" -c "DELETE FROM seller_profiles WHERE user_id IN (SELECT id FROM users WHERE email = '${EMAIL}');" >/dev/null
psql "$DATABASE_URL" -c "DELETE FROM users WHERE email = '${EMAIL}';" >/dev/null

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' \
  -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${EMAIL}\",\"password\":\"SellerPass!45\",\"role\":\"SELLER\",\"storeName\":\"${STORE_NAME}\",\"bio\":\"${BIO}\"}" > "$STATUS_FILE"

# Then
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "201" ]
grep -F '"email":"'"${EMAIL}"'"' "$RESPONSE_FILE" >/dev/null
grep -F '"role":"SELLER"' "$RESPONSE_FILE" >/dev/null
grep -F '"status":"PENDING"' "$RESPONSE_FILE" >/dev/null
grep -F '"storeName":"'"${STORE_NAME}"'"' "$RESPONSE_FILE" >/dev/null
grep -F '"bio":"'"${BIO}"'"' "$RESPONSE_FILE" >/dev/null
DB_ROW="$(psql "$DATABASE_URL" -t -A -F '|' -c "SELECT u.email, sp.store_name, sp.bio FROM users u JOIN seller_profiles sp ON sp.user_id = u.id WHERE u.email = '${EMAIL}';")"
[ "$DB_ROW" = "${EMAIL}|${STORE_NAME}|${BIO}" ]

echo "CODEVALID_TEST_ASSERTION_OK:seller_signup_with_optional_fields"

# Cleanup
psql "$DATABASE_URL" -c "DELETE FROM seller_profiles WHERE user_id IN (SELECT id FROM users WHERE email = '${EMAIL}');" >/dev/null
psql "$DATABASE_URL" -c "DELETE FROM users WHERE email = '${EMAIL}';" >/dev/null
