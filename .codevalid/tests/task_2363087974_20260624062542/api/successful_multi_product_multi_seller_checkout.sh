#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
BUYER_EMAIL="buyer-${CASE_SUFFIX}@example.com"
SELLER_A_EMAIL="seller-a-${CASE_SUFFIX}@example.com"
SELLER_B_EMAIL="seller-b-${CASE_SUFFIX}@example.com"
PASSWORD='Pass12345!'
STORE_A="Craft Store A ${CASE_SUFFIX}"
STORE_B="Craft Store B ${CASE_SUFFIX}"
PRODUCT_A_TITLE="Item A ${CASE_SUFFIX}"
PRODUCT_B_TITLE="Item B ${CASE_SUFFIX}"
RESPONSE_FILE="/tmp/successful_multi_product_multi_seller_checkout_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/successful_multi_product_multi_seller_checkout_${CASE_SUFFIX}.status"
PRODUCT_A_FILE="/tmp/multi_a_${CASE_SUFFIX}.json"
PRODUCT_B_FILE="/tmp/multi_b_${CASE_SUFFIX}.json"
cleanup() {
  psql "$DATABASE_URL" <<SQL >/dev/null
DELETE FROM order_items WHERE order_id IN (SELECT id FROM orders WHERE buyer_id IN (SELECT id FROM users WHERE email = '${BUYER_EMAIL}'));
DELETE FROM orders WHERE buyer_id IN (SELECT id FROM users WHERE email = '${BUYER_EMAIL}');
DELETE FROM products WHERE title IN ('${PRODUCT_A_TITLE}','${PRODUCT_B_TITLE}');
DELETE FROM seller_profiles WHERE store_name IN ('${STORE_A}','${STORE_B}');
DELETE FROM users WHERE email IN ('${BUYER_EMAIL}','${SELLER_A_EMAIL}','${SELLER_B_EMAIL}');
SQL
  rm -f "$RESPONSE_FILE" "$STATUS_FILE" "$PRODUCT_A_FILE" "$PRODUCT_B_FILE"
}
trap cleanup EXIT

# Given
SELLER_A_RESP="$(curl -sS -X POST "$BASE_URL/auth/register" -H 'Content-Type: application/json' --data "{\"email\":\"${SELLER_A_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_A}\",\"bio\":\"Bio A\"}")"
SELLER_B_RESP="$(curl -sS -X POST "$BASE_URL/auth/register" -H 'Content-Type: application/json' --data "{\"email\":\"${SELLER_B_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_B}\",\"bio\":\"Bio B\"}")"
SELLER_A_TOKEN="$(printf '%s' "$SELLER_A_RESP" | jq -r '.token')"
SELLER_B_TOKEN="$(printf '%s' "$SELLER_B_RESP" | jq -r '.token')"
[ "$SELLER_A_TOKEN" != "null" ]
[ "$SELLER_B_TOKEN" != "null" ]
psql "$DATABASE_URL" -c "UPDATE users SET status = 'ACTIVE' WHERE email IN ('${SELLER_A_EMAIL}','${SELLER_B_EMAIL}');" >/dev/null
curl -sS -X POST "$BASE_URL/products" -H "Authorization: Bearer ${SELLER_A_TOKEN}" -H 'Content-Type: application/json' --data "{\"title\":\"${PRODUCT_A_TITLE}\",\"description\":\"Desc A\",\"category\":\"crafts\",\"price_cents\":1000,\"stock_qty\":5,\"photos\":[\"https://example.com/a-${CASE_SUFFIX}.jpg\"]}" > "$PRODUCT_A_FILE"
curl -sS -X POST "$BASE_URL/products" -H "Authorization: Bearer ${SELLER_B_TOKEN}" -H 'Content-Type: application/json' --data "{\"title\":\"${PRODUCT_B_TITLE}\",\"description\":\"Desc B\",\"category\":\"crafts\",\"price_cents\":3000,\"stock_qty\":3,\"photos\":[\"https://example.com/b-${CASE_SUFFIX}.jpg\"]}" > "$PRODUCT_B_FILE"
PRODUCT_A_ID="$(jq -r '.id' "$PRODUCT_A_FILE")"
PRODUCT_B_ID="$(jq -r '.id' "$PRODUCT_B_FILE")"
[ "$PRODUCT_A_ID" != "null" ]
[ "$PRODUCT_B_ID" != "null" ]
BUYER_RESP="$(curl -sS -X POST "$BASE_URL/auth/register" -H 'Content-Type: application/json' --data "{\"email\":\"${BUYER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"BUYER\"}")"
BUYER_TOKEN="$(printf '%s' "$BUYER_RESP" | jq -r '.token')"
[ "$BUYER_TOKEN" != "null" ]

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' \
  -X POST "$BASE_URL/orders/checkout" \
  -H "Authorization: Bearer ${BUYER_TOKEN}" \
  -H 'Content-Type: application/json' \
  --data "{\"items\":[{\"product_id\":\"${PRODUCT_A_ID}\",\"qty\":2},{\"product_id\":\"${PRODUCT_B_ID}\",\"qty\":1}]}" > "$STATUS_FILE"

# Then
[ "$(cat "$STATUS_FILE")" = "200" ]
jq -e '.totalCents == 5000' "$RESPONSE_FILE" >/dev/null
jq -e '.platformFeeCents == 500' "$RESPONSE_FILE" >/dev/null
jq -e --arg a "$PRODUCT_A_ID" --arg b "$PRODUCT_B_ID" '([.items[] | select(.productId == $a) | .sellerPayoutCents] | .[0]) == 1800 and ([.items[] | select(.productId == $b) | .sellerPayoutCents] | .[0]) == 2700' "$RESPONSE_FILE" >/dev/null
[ "$(psql "$DATABASE_URL" -t -A -c "SELECT stock_qty FROM products WHERE id='${PRODUCT_A_ID}';")" = "3" ]
[ "$(psql "$DATABASE_URL" -t -A -c "SELECT stock_qty FROM products WHERE id='${PRODUCT_B_ID}';")" = "2" ]

echo "CODEVALID_TEST_ASSERTION_OK:successful_multi_product_multi_seller_checkout"

# Cleanup
:
