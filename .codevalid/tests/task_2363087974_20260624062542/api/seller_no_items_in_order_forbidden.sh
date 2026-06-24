#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
SELLER_ONE_EMAIL="seller-one-${CASE_SUFFIX}@example.com"
SELLER_TWO_EMAIL="seller-two-${CASE_SUFFIX}@example.com"
BUYER_EMAIL="buyer-noitems-${CASE_SUFFIX}@example.com"
PASSWORD='Pass12345!'
STORE_ONE_NAME="Store One ${CASE_SUFFIX}"
STORE_TWO_NAME="Store Two ${CASE_SUFFIX}"
PRODUCT_TITLE="Other Seller Product ${CASE_SUFFIX}"
RESPONSE_FILE="/tmp/seller_no_items_in_order_forbidden_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/seller_no_items_in_order_forbidden_${CASE_SUFFIX}.status"
PRODUCT_FILE="/tmp/seller_no_items_in_order_forbidden_product_${CASE_SUFFIX}.json"
CHECKOUT_FILE="/tmp/seller_no_items_in_order_forbidden_checkout_${CASE_SUFFIX}.json"
cleanup() {
  if [ -f "$CHECKOUT_FILE" ]; then
    ORDER_ID_CLEANUP="$(jq -r '.order_id // empty' "$CHECKOUT_FILE" 2>/dev/null || true)"
    if [ -n "${ORDER_ID_CLEANUP:-}" ]; then
      psql "$DATABASE_URL" -c "DELETE FROM order_items WHERE order_id='${ORDER_ID_CLEANUP}';" >/dev/null 2>&1 || true
      psql "$DATABASE_URL" -c "DELETE FROM orders WHERE id='${ORDER_ID_CLEANUP}';" >/dev/null 2>&1 || true
    fi
  fi
  psql "$DATABASE_URL" <<SQL >/dev/null 2>&1 || true
DELETE FROM products WHERE title='${PRODUCT_TITLE}';
DELETE FROM seller_profiles WHERE store_name IN ('${STORE_ONE_NAME}','${STORE_TWO_NAME}');
DELETE FROM users WHERE email IN ('${SELLER_ONE_EMAIL}','${SELLER_TWO_EMAIL}','${BUYER_EMAIL}');
SQL
  rm -f "$RESPONSE_FILE" "$STATUS_FILE" "$PRODUCT_FILE" "$CHECKOUT_FILE"
}
trap cleanup EXIT

# Given
SELLER_ONE_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_ONE_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_ONE_NAME}\",\"bio\":\"Seller one bio ${CASE_SUFFIX}\"}" | jq -r '.token')"
SELLER_TWO_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_TWO_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_TWO_NAME}\",\"bio\":\"Seller two bio ${CASE_SUFFIX}\"}" | jq -r '.token')"
[ "$SELLER_ONE_TOKEN" != "null" ]
[ "$SELLER_TWO_TOKEN" != "null" ]
psql "$DATABASE_URL" -c "UPDATE users SET status='ACTIVE' WHERE email IN ('${SELLER_ONE_EMAIL}','${SELLER_TWO_EMAIL}');" >/dev/null
curl -sS -o "$PRODUCT_FILE" -X POST "$BASE_URL/products" \
  -H "Authorization: Bearer ${SELLER_TWO_TOKEN}" \
  -H 'Content-Type: application/json' \
  --data "{\"title\":\"${PRODUCT_TITLE}\",\"description\":\"Other shop item\",\"category\":\"crafts\",\"price_cents\":4100,\"stock_qty\":3,\"photos\":[\"https://example.com/noitems-${CASE_SUFFIX}.jpg\"]}"
PRODUCT_ID="$(jq -r '.id' "$PRODUCT_FILE")"
[ "$PRODUCT_ID" != "null" ]
BUYER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${BUYER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"BUYER\"}" | jq -r '.token')"
[ "$BUYER_TOKEN" != "null" ]
curl -sS -o "$CHECKOUT_FILE" -X POST "$BASE_URL/orders/checkout" \
  -H "Authorization: Bearer ${BUYER_TOKEN}" \
  -H 'Content-Type: application/json' \
  --data "{\"items\":[{\"product_id\":\"${PRODUCT_ID}\",\"qty\":1}]}"
ORDER_ID="$(jq -r '.order_id' "$CHECKOUT_FILE")"
[ "$ORDER_ID" != "null" ]
[ "$(psql "$DATABASE_URL" -t -A -c "SELECT status FROM orders WHERE id='${ORDER_ID}';")" = "PAID" ]

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST \
  "$BASE_URL/orders/${ORDER_ID}/ship" \
  -H "Authorization: Bearer ${SELLER_ONE_TOKEN}" > "$STATUS_FILE"

# Then
[ "$(cat "$STATUS_FILE")" = "403" ]
jq -e '.error == "No items for your shop in this order"' "$RESPONSE_FILE" >/dev/null
[ "$(psql "$DATABASE_URL" -t -A -c "SELECT status FROM orders WHERE id='${ORDER_ID}';")" = "PAID" ]

echo "CODEVALID_TEST_ASSERTION_OK:seller_no_items_in_order_forbidden"

# Cleanup
:
