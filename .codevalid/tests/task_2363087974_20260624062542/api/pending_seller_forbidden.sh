#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
TEST_ID="pending_seller_forbidden"
SELLER_EMAIL="seller-pending-${CASE_SUFFIX}@example.com"
SELLER_PASSWORD="SellerPass123!"
RESPONSE_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.status"
LOGIN_RESPONSE_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.json"
LOGIN_STATUS_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.status"
cleanup_files() {
  rm -f "$RESPONSE_FILE" "$STATUS_FILE" "$LOGIN_RESPONSE_FILE" "$LOGIN_STATUS_FILE"
}
trap cleanup_files EXIT

# Given — create a pending seller account via public registration
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"Pending Shop ${CASE_SUFFIX}\",\"bio\":\"Pending bio\"}" > "$STATUS_FILE"
[ "$(cat "$STATUS_FILE")" = "201" ]
curl -sS -o "$LOGIN_RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/login" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\"}" > "$LOGIN_STATUS_FILE"
[ "$(cat "$LOGIN_STATUS_FILE")" = "200" ]
TOKEN="$(jq -r '.token' "$LOGIN_RESPONSE_FILE")"
[ "$TOKEN" != "null" ]

# When — pending seller attempts product creation
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN" \
  --data "{\"title\":\"Pending Product ${CASE_SUFFIX}\",\"description\":\"Should fail\",\"category\":\"MISC\",\"price_cents\":1500,\"stock_qty\":2,\"photos\":[]}" > "$STATUS_FILE"

# Then — assert pending-seller rejection
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "403" ]
jq -e '.error == "Seller account must be approved before listing products"' "$RESPONSE_FILE" >/dev/null
psql "$DATABASE_URL" -t -A -c "SELECT COUNT(*) FROM products WHERE title = 'Pending Product ${CASE_SUFFIX}';" | grep -Fx '0' >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:pending_seller_forbidden"

# Cleanup — remove seller account and profile
psql "$DATABASE_URL" -c "DELETE FROM seller_profiles WHERE user_id IN (SELECT id FROM users WHERE email = '${SELLER_EMAIL}'); DELETE FROM users WHERE email = '${SELLER_EMAIL}';" >/dev/null
