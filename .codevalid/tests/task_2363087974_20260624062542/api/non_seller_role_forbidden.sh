#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
TEST_ID="non_seller_role_forbidden"
BUYER_EMAIL="buyer-${CASE_SUFFIX}@example.com"
BUYER_PASSWORD="BuyerPass123!"
RESPONSE_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.status"
LOGIN_RESPONSE_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.json"
LOGIN_STATUS_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.status"
cleanup_files() {
  rm -f "$RESPONSE_FILE" "$STATUS_FILE" "$LOGIN_RESPONSE_FILE" "$LOGIN_STATUS_FILE"
}
trap cleanup_files EXIT

# Given — create an active buyer account
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${BUYER_EMAIL}\",\"password\":\"${BUYER_PASSWORD}\",\"role\":\"BUYER\"}" > "$STATUS_FILE"
[ "$(cat "$STATUS_FILE")" = "201" ]
curl -sS -o "$LOGIN_RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/login" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${BUYER_EMAIL}\",\"password\":\"${BUYER_PASSWORD}\"}" > "$LOGIN_STATUS_FILE"
[ "$(cat "$LOGIN_STATUS_FILE")" = "200" ]
TOKEN="$(jq -r '.token' "$LOGIN_RESPONSE_FILE")"
[ "$TOKEN" != "null" ]

# When — attempt to create a product as non-seller
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN" \
  --data "{\"title\":\"Forbidden Product ${CASE_SUFFIX}\",\"description\":\"Should fail\",\"category\":\"MISC\",\"price_cents\":1200,\"stock_qty\":4,\"photos\":[]}" > "$STATUS_FILE"

# Then — assert seller-only rejection and no product created
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "403" ]
jq -e '.error == "Seller access required"' "$RESPONSE_FILE" >/dev/null
psql "$DATABASE_URL" -t -A -c "SELECT COUNT(*) FROM products WHERE title = 'Forbidden Product ${CASE_SUFFIX}';" | grep -Fx '0' >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:non_seller_role_forbidden"

# Cleanup — remove created buyer account
psql "$DATABASE_URL" -c "DELETE FROM users WHERE email = '${BUYER_EMAIL}';" >/dev/null
