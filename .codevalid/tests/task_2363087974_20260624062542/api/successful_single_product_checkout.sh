#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
BUYER_EMAIL="buyer-${CASE_SUFFIX}@example.com"
SELLER_EMAIL="seller-${CASE_SUFFIX}@example.com"
BUYER_PASSWORD='BuyerPass123!'
SELLER_PASSWORD='SellerPass123!'
STORE_NAME="Artisan Crafts ${CASE_SUFFIX}"
PRODUCT_TITLE="Handcrafted Mug ${CASE_SUFFIX}"
RESPONSE_FILE="/tmp/successful_single_product_checkout_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/successful_single_product_checkout_${CASE_SUFFIX}.status"
PRODUCT_FILE="/tmp/successful_single_product_checkout_product_${CASE_SUFFIX}.json"
cleanup() {
  psql "$DATABASE_URL" <<SQL >/dev/null
DELETE FROM order_items WHERE order_id IN (SELECT id FROM orders WHERE buyer_id IN (SELECT id FROM users WHERE email = '${BUYER_EMAIL}'));
DELETE FROM orders WHERE buyer_id IN (SELECT id FROM users WHERE email = '${BUYER_EMAIL}');
DELETE FROM products WHERE title = '${PRODUCT_TITLE}';
DELETE FROM seller_profiles WHERE store_name = '${STORE_NAME}';
DELETE FROM users WHERE email IN ('${BUYER_EMAIL}', '${SELLER_EMAIL}');
SQL
  rm -f "$RESPONSE_FILE" "$STATUS_FILE" "$PRODUCT_FILE"
}
trap cleanup EXIT

# Given
SELLER_RESP="$(curl -sS -X POST "$BASE_URL/auth/register" -H 'Content-Type: application/json' --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_NAME}\",\"bio\":\"Bio ${CASE_SUFFIX}\"}")"
SELLER_TOKEN="$(printf '%s' "$SELLER_RESP" | jq -r '.token')"
[ "$SELLER_TOKEN" != "null" ]
psql "$DATABASE_URL" -c "UPDATE users SET status = 'ACTIVE' WHERE email = '${SELLER_EMAIL}';" >/dev/null
curl -sS -X POST "$BASE_URL/products" \
  -H "Authorization: Bearer ${SELLER_TOKEN}" \
  -H 'Content-Type: application/json' \
  --data "{\"title\":\"${PRODUCT_TITLE}\",\"description\":\"A handmade mug\",\"category\":\"ceramics\",\"price_cents\":2500,\"stock_qty\":10,\"photos\":[\"https://example.com/mug-${CASE_SUFFIX}.jpg\"]}" > "$PRODUCT_FILE"
PRODUCT_ID="$(jq -r '.id' "$PRODUCT_FILE")"
[ "$PRODUCT_ID" != "null" ]
BUYER_RESP="$(curl -sS -X POST "$BASE_URL/auth/register" -H 'Content-Type: application/json' --data "{\"email\":\"${BUYER_EMAIL}\",\"password\":\"${BUYER_PASSWORD}\",\"role\":\"BUYER\"}")"
BUYER_TOKEN="$(printf '%s' "$BUYER_RESP" | jq -r '.token')"
[ "$BUYER_TOKEN" != "null" ]

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' \
  -X POST "$BASE_URL/orders/checkout" \
  -H "Authorization: Bearer ${BUYER_TOKEN}" \
  -H 'Content-Type: application/json' \
  --data "{\"items\":[{\"product_id\":\"${PRODUCT_ID}\",\"qty\":2}]}" > "$STATUS_FILE"

# Then
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "200" ]
jq -e '.status == "PAID"' "$RESPONSE_FILE" >/dev/null
jq -e '.totalCents == 5000' "$RESPONSE_FILE" >/dev/null
jq -e '.platformFeeCents == 500' "$RESPONSE_FILE" >/dev/null
jq -e --arg pid "$PRODUCT_ID" '.items | length == 1 and .[0].productId == $pid and .[0].qty == 2 and .[0].priceAtPurchase == 2500 and .[0].sellerPayoutCents == 4500' "$RESPONSE_FILE" >/dev/null
STOCK_QTY="$(psql "$DATABASE_URL" -t -A -c "SELECT stock_qty FROM products WHERE id = '${PRODUCT_ID}';")"
[ "$STOCK_QTY" = "8" ]

echo "CODEVALID_TEST_ASSERTION_OK:successful_single_product_checkout"

# Cleanup
:
