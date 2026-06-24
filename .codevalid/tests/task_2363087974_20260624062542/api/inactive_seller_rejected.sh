#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
ACTIVE_SELLER_EMAIL="inactive-setup-owner-${CASE_SUFFIX}@example.com"
INACTIVE_SELLER_EMAIL="inactive-actor-${CASE_SUFFIX}@example.com"
BUYER_EMAIL="inactive-buyer-${CASE_SUFFIX}@example.com"
PASSWORD='Pass12345!'
STORE_NAME_ACTIVE="Inactive Setup Store ${CASE_SUFFIX}"
STORE_NAME_INACTIVE="Inactive Actor Store ${CASE_SUFFIX}"
PRODUCT_TITLE="Inactive Reject Product ${CASE_SUFFIX}"
PRODUCT_FILE="/tmp/inactive_seller_rejected_product_${CASE_SUFFIX}.json"
CHECKOUT_FILE="/tmp/inactive_seller_rejected_checkout_${CASE_SUFFIX}.json"
RESPONSE_FILE="/tmp/inactive_seller_rejected_response_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/inactive_seller_rejected_status_${CASE_SUFFIX}.txt"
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
DELETE FROM seller_profiles WHERE store_name IN ('${STORE_NAME_ACTIVE}','${STORE_NAME_INACTIVE}');
DELETE FROM users WHERE email IN ('${ACTIVE_SELLER_EMAIL}','${INACTIVE_SELLER_EMAIL}','${BUYER_EMAIL}');
SQL
  rm -f "$PRODUCT_FILE" "$CHECKOUT_FILE" "$RESPONSE_FILE" "$STATUS_FILE"
}
trap cleanup EXIT

# Given
ACTIVE_SELLER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${ACTIVE_SELLER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_NAME_ACTIVE}\",\"bio\":\"Setup owner ${CASE_SUFFIX}\"}" | jq -r '.token')"
[ "$ACTIVE_SELLER_TOKEN" != "null" ]
psql "$DATABASE_URL" -c "UPDATE users SET status='ACTIVE' WHERE email='${ACTIVE_SELLER_EMAIL}';" >/dev/null
curl -sS -o "$PRODUCT_FILE" -X POST "$BASE_URL/products" \
  -H "Authorization: Bearer ${ACTIVE_SELLER_TOKEN}" \
  -H 'Content-Type: application/json' \
  --data "{\"title\":\"${PRODUCT_TITLE}\",\"description\":\"Ships only for active sellers\",\"category\":\"crafts\",\"price_cents\":2200,\"stock_qty\":4,\"photos\":[\"https://example.com/${CASE_SUFFIX}.jpg\"]}"
PRODUCT_ID="$(jq -r '.id' "$PRODUCT_FILE")"
[ "$PRODUCT_ID" != "null" ]
INACTIVE_SELLER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${INACTIVE_SELLER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_NAME_INACTIVE}\",\"bio\":\"Inactive seller ${CASE_SUFFIX}\"}" | jq -r '.token')"
[ "$INACTIVE_SELLER_TOKEN" != "null" ]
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
STATUS_BEFORE="$(psql "$DATABASE_URL" -t -A -c "SELECT status FROM orders WHERE id='${ORDER_ID}';")"
[ "$STATUS_BEFORE" = "PAID" ]

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST \
  "$BASE_URL/orders/${ORDER_ID}/ship" \
  -H "Authorization: Bearer ${INACTIVE_SELLER_TOKEN}" > "$STATUS_FILE"

# Then
[ "$(cat "$STATUS_FILE")" = "403" ]
jq -e '.error == "Active seller required"' "$RESPONSE_FILE" >/dev/null
[ "$(psql "$DATABASE_URL" -t -A -c "SELECT status FROM orders WHERE id='${ORDER_ID}';")" = "$STATUS_BEFORE" ]

echo "CODEVALID_TEST_ASSERTION_OK:inactive_seller_rejected"

# Cleanup
:
