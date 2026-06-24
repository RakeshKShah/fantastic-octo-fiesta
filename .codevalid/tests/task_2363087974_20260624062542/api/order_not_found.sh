#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
SELLER_EMAIL="order-not-found-${CASE_SUFFIX}@example.com"
PASSWORD='Pass12345!'
STORE_NAME="Order Not Found Store ${CASE_SUFFIX}"
RESPONSE_FILE="/tmp/order_not_found_response_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/order_not_found_status_${CASE_SUFFIX}.txt"
cleanup() {
  psql "$DATABASE_URL" <<SQL >/dev/null 2>&1 || true
DELETE FROM seller_profiles WHERE store_name='${STORE_NAME}';
DELETE FROM users WHERE email='${SELLER_EMAIL}';
SQL
  rm -f "$RESPONSE_FILE" "$STATUS_FILE"
}
trap cleanup EXIT

# Given
SELLER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_NAME}\",\"bio\":\"Missing order case ${CASE_SUFFIX}\"}" | jq -r '.token')"
[ "$SELLER_TOKEN" != "null" ]
psql "$DATABASE_URL" -c "UPDATE users SET status='ACTIVE' WHERE email='${SELLER_EMAIL}';" >/dev/null
MISSING_ORDER_ID="missing-order-${CASE_SUFFIX}"

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST \
  "$BASE_URL/orders/${MISSING_ORDER_ID}/ship" \
  -H "Authorization: Bearer ${SELLER_TOKEN}" > "$STATUS_FILE"

# Then
[ "$(cat "$STATUS_FILE")" = "404" ]
jq -e '.error == "Order not found"' "$RESPONSE_FILE" >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:order_not_found"

# Cleanup
:
