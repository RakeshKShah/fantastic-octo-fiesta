#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
OWNER_SELLER_EMAIL="owner-seller-${CASE_SUFFIX}@example.com"
OTHER_SELLER_EMAIL="other-seller-${CASE_SUFFIX}@example.com"
BUYER_EMAIL="buyer-no-items-${CASE_SUFFIX}@example.com"
PASSWORD='Pass12345!'
OWNER_STORE_NAME="Owner Store ${CASE_SUFFIX}"
OTHER_STORE_NAME="Other Store ${CASE_SUFFIX}"
PRODUCT_TITLE="Owner Only Product ${CASE_SUFFIX}"
PRODUCT_FILE="/tmp/no_seller_items_for_order_product_${CASE_SUFFIX}.json"
CHECKOUT_FILE="/tmp/no_seller_items_for_order_checkout_${CASE_SUFFIX}.json"
RESPONSE_FILE="/tmp/no_seller_items_for_order_response_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/no_seller_items_for_order_status_${CASE_SUFFIX}.txt"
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
DELETE FROM seller_profiles WHERE store_name IN ('${OWNER_STORE_NAME}','${OTHER_STORE_NAME}');
DELETE FROM users WHERE email IN ('${OWNER_SELLER_EMAIL}','${OTHER_SELLER_EMAIL}','${BUYER_EMAIL}');
SQL
  rm -f "$PRODUCT_FILE" "$CHECKOUT_FILE" "$RESPONSE_FILE" "$STATUS_FILE"
}
trap cleanup EXIT

# Given
OWNER_SELLER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${OWNER_SELLER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${OWNER_STORE_NAME}\",\"bio\":\"Order owner ${CASE_SUFFIX}\"}" | jq -r '.token')"
[ "$OWNER_SELLER_TOKEN" != "null" ]
psql "$DATABASE_URL" -c "UPDATE users SET status='ACTIVE' WHERE email='${OWNER_SELLER_EMAIL}';" >/dev/null
curl -sS -o "$PRODUCT_FILE" -X POST "$BASE_URL/products" \
  -H "Authorization: Bearer ${OWNER_SELLER_TOKEN}" \
  -H 'Content-Type: application/json' \
  --data "{\"title\":\"${PRODUCT_TITLE}\",\"description\":\"Belongs to another seller\",\"category\":\"crafts\",\"price_cents\":2600,\"stock_qty\":4,\"photos\":[\"https://example.com/${CASE_SUFFIX}.jpg\"]}"
PRODUCT_ID="$(jq -r '.id' "$PRODUCT_FILE")"
[ "$PRODUCT_ID" != "null" ]
OTHER_SELLER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${OTHER_SELLER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${OTHER_STORE_NAME}\",\"bio\":\"No matching order items ${CASE_SUFFIX}\"}" | jq -r '.token')"
[ "$OTHER_SELLER_TOKEN" != "null" ]
psql "$DATABASE_URL" -c "UPDATE users SET status='ACTIVE' WHERE email='${OTHER_SELLER_EMAIL}';" >/dev/null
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
  -H "Authorization: Bearer ${OTHER_SELLER_TOKEN}" > "$STATUS_FILE"

# Then
[ "$(cat "$STATUS_FILE")" = "403" ]
jq -e '.error == "No items for your shop in this order"' "$RESPONSE_FILE" >/dev/null
[ "$(psql "$DATABASE_URL" -t -A -c "SELECT status FROM orders WHERE id='${ORDER_ID}';")" = "PAID" ]

echo "CODEVALID_TEST_ASSERTION_OK:no_seller_items_for_order"

# Cleanup
:
