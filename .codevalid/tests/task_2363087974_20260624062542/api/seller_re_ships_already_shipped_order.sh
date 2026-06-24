#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
SELLER_EMAIL="seller-reship-${CASE_SUFFIX}@example.com"
BUYER_EMAIL="buyer-reship-${CASE_SUFFIX}@example.com"
PASSWORD='Pass12345!'
STORE_NAME="Reship Store ${CASE_SUFFIX}"
PRODUCT_TITLE="Reship Product ${CASE_SUFFIX}"
RESPONSE_FILE="/tmp/seller_re_ships_already_shipped_order_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/seller_re_ships_already_shipped_order_${CASE_SUFFIX}.status"
PRODUCT_FILE="/tmp/seller_re_ships_already_shipped_order_product_${CASE_SUFFIX}.json"
CHECKOUT_FILE="/tmp/seller_re_ships_already_shipped_order_checkout_${CASE_SUFFIX}.json"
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
DELETE FROM seller_profiles WHERE store_name='${STORE_NAME}';
DELETE FROM users WHERE email IN ('${SELLER_EMAIL}','${BUYER_EMAIL}');
SQL
  rm -f "$RESPONSE_FILE" "$STATUS_FILE" "$PRODUCT_FILE" "$CHECKOUT_FILE"
}
trap cleanup EXIT

# Given
SELLER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_NAME}\",\"bio\":\"Reship bio ${CASE_SUFFIX}\"}" | jq -r '.token')"
[ "$SELLER_TOKEN" != "null" ]
psql "$DATABASE_URL" -c "UPDATE users SET status='ACTIVE' WHERE email='${SELLER_EMAIL}';" >/dev/null
curl -sS -o "$PRODUCT_FILE" -X POST "$BASE_URL/products" \
  -H "Authorization: Bearer ${SELLER_TOKEN}" \
  -H 'Content-Type: application/json' \
  --data "{\"title\":\"${PRODUCT_TITLE}\",\"description\":\"Ship twice\",\"category\":\"crafts\",\"price_cents\":2800,\"stock_qty\":4,\"photos\":[\"https://example.com/reship-${CASE_SUFFIX}.jpg\"]}"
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
psql "$DATABASE_URL" -c "UPDATE orders SET status='SHIPPED' WHERE id='${ORDER_ID}';" >/dev/null
[ "$(psql "$DATABASE_URL" -t -A -c "SELECT status FROM orders WHERE id='${ORDER_ID}';")" = "SHIPPED" ]

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST \
  "$BASE_URL/orders/${ORDER_ID}/ship" \
  -H "Authorization: Bearer ${SELLER_TOKEN}" > "$STATUS_FILE"

# Then
[ "$(cat "$STATUS_FILE")" = "200" ]
jq -e '.success == true and .status == "SHIPPED"' "$RESPONSE_FILE" >/dev/null
[ "$(psql "$DATABASE_URL" -t -A -c "SELECT status FROM orders WHERE id='${ORDER_ID}';")" = "SHIPPED" ]

echo "CODEVALID_TEST_ASSERTION_OK:seller_re_ships_already_shipped_order"

# Cleanup
:
