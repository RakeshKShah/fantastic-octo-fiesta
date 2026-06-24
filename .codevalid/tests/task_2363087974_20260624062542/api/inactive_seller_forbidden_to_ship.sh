#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
INACTIVE_SELLER_EMAIL="seller-inactive-${CASE_SUFFIX}@example.com"
ACTIVE_SELLER_EMAIL="active-seller-${CASE_SUFFIX}@example.com"
BUYER_EMAIL="buyer-inactive-${CASE_SUFFIX}@example.com"
PASSWORD='Pass12345!'
INACTIVE_STORE_NAME="Inactive Store ${CASE_SUFFIX}"
ACTIVE_STORE_NAME="Active Source Store ${CASE_SUFFIX}"
PRODUCT_TITLE="Inactive Ship Product ${CASE_SUFFIX}"
RESPONSE_FILE="/tmp/inactive_seller_forbidden_to_ship_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/inactive_seller_forbidden_to_ship_${CASE_SUFFIX}.status"
PRODUCT_FILE="/tmp/inactive_seller_forbidden_to_ship_product_${CASE_SUFFIX}.json"
CHECKOUT_FILE="/tmp/inactive_seller_forbidden_to_ship_checkout_${CASE_SUFFIX}.json"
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
DELETE FROM seller_profiles WHERE store_name IN ('${INACTIVE_STORE_NAME}','${ACTIVE_STORE_NAME}');
DELETE FROM users WHERE email IN ('${INACTIVE_SELLER_EMAIL}','${ACTIVE_SELLER_EMAIL}','${BUYER_EMAIL}');
SQL
  rm -f "$RESPONSE_FILE" "$STATUS_FILE" "$PRODUCT_FILE" "$CHECKOUT_FILE"
}
trap cleanup EXIT

# Given
INACTIVE_SELLER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${INACTIVE_SELLER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${INACTIVE_STORE_NAME}\",\"bio\":\"Inactive bio ${CASE_SUFFIX}\"}" | jq -r '.token')"
[ "$INACTIVE_SELLER_TOKEN" != "null" ]
psql "$DATABASE_URL" -c "UPDATE users SET status='INACTIVE' WHERE email='${INACTIVE_SELLER_EMAIL}';" >/dev/null
ACTIVE_SELLER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${ACTIVE_SELLER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${ACTIVE_STORE_NAME}\",\"bio\":\"Active bio ${CASE_SUFFIX}\"}" | jq -r '.token')"
[ "$ACTIVE_SELLER_TOKEN" != "null" ]
psql "$DATABASE_URL" -c "UPDATE users SET status='ACTIVE' WHERE email='${ACTIVE_SELLER_EMAIL}';" >/dev/null
curl -sS -o "$PRODUCT_FILE" -X POST "$BASE_URL/products" \
  -H "Authorization: Bearer ${ACTIVE_SELLER_TOKEN}" \
  -H 'Content-Type: application/json' \
  --data "{\"title\":\"${PRODUCT_TITLE}\",\"description\":\"Inactive ship\",\"category\":\"crafts\",\"price_cents\":3200,\"stock_qty\":3,\"photos\":[\"https://example.com/inactive-${CASE_SUFFIX}.jpg\"]}"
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
  -H "Authorization: Bearer ${INACTIVE_SELLER_TOKEN}" > "$STATUS_FILE"

# Then
[ "$(cat "$STATUS_FILE")" = "403" ]
jq -e '.error == "Active seller required"' "$RESPONSE_FILE" >/dev/null
[ "$(psql "$DATABASE_URL" -t -A -c "SELECT status FROM orders WHERE id='${ORDER_ID}';")" = "PAID" ]

echo "CODEVALID_TEST_ASSERTION_OK:inactive_seller_forbidden_to_ship"

# Cleanup
:
