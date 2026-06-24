#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
BUYER_EMAIL="buyer-${CASE_SUFFIX}@example.com"
SELLER_EMAIL="seller-${CASE_SUFFIX}@example.com"
PASSWORD='Pass12345!'
STORE_NAME="Stock Store ${CASE_SUFFIX}"
PRODUCT_TITLE="Limited Item ${CASE_SUFFIX}"
RESPONSE_FILE="/tmp/product_unavailable_insufficient_stock_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/product_unavailable_insufficient_stock_${CASE_SUFFIX}.status"
PRODUCT_FILE="/tmp/stock_${CASE_SUFFIX}.json"
cleanup() {
  psql "$DATABASE_URL" <<SQL >/dev/null
DELETE FROM order_items WHERE order_id IN (SELECT id FROM orders WHERE buyer_id IN (SELECT id FROM users WHERE email = '${BUYER_EMAIL}'));
DELETE FROM orders WHERE buyer_id IN (SELECT id FROM users WHERE email = '${BUYER_EMAIL}');
DELETE FROM products WHERE title='${PRODUCT_TITLE}';
DELETE FROM seller_profiles WHERE store_name='${STORE_NAME}';
DELETE FROM users WHERE email IN ('${BUYER_EMAIL}','${SELLER_EMAIL}');
SQL
  rm -f "$RESPONSE_FILE" "$STATUS_FILE" "$PRODUCT_FILE"
}
trap cleanup EXIT

# Given
SELLER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" -H 'Content-Type: application/json' --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_NAME}\",\"bio\":\"Bio\"}" | jq -r '.token')"
[ "$SELLER_TOKEN" != "null" ]
psql "$DATABASE_URL" -c "UPDATE users SET status='ACTIVE' WHERE email='${SELLER_EMAIL}';" >/dev/null
curl -sS -X POST "$BASE_URL/products" -H "Authorization: Bearer ${SELLER_TOKEN}" -H 'Content-Type: application/json' --data "{\"title\":\"${PRODUCT_TITLE}\",\"description\":\"Desc\",\"category\":\"crafts\",\"price_cents\":5000,\"stock_qty\":2,\"photos\":[\"https://example.com/limited-${CASE_SUFFIX}.jpg\"]}" > "$PRODUCT_FILE"
PRODUCT_ID="$(jq -r '.id' "$PRODUCT_FILE")"
[ "$PRODUCT_ID" != "null" ]
BUYER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" -H 'Content-Type: application/json' --data "{\"email\":\"${BUYER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"BUYER\"}" | jq -r '.token')"
[ "$BUYER_TOKEN" != "null" ]

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/orders/checkout" -H "Authorization: Bearer ${BUYER_TOKEN}" -H 'Content-Type: application/json' --data "{\"items\":[{\"product_id\":\"${PRODUCT_ID}\",\"qty\":5}]}" > "$STATUS_FILE"

# Then
[ "$(cat "$STATUS_FILE")" = "400" ]
jq -e --arg pid "$PRODUCT_ID" '.error == ("Product " + $pid + " unavailable")' "$RESPONSE_FILE" >/dev/null
[ "$(psql "$DATABASE_URL" -t -A -c "SELECT COUNT(*) FROM orders WHERE buyer_id = (SELECT id FROM users WHERE email='${BUYER_EMAIL}');")" = "0" ]
[ "$(psql "$DATABASE_URL" -t -A -c "SELECT stock_qty FROM products WHERE id='${PRODUCT_ID}';")" = "2" ]

echo "CODEVALID_TEST_ASSERTION_OK:product_unavailable_insufficient_stock"

# Cleanup
:
