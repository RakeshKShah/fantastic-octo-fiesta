#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
TEST_ID="get_dashboard_reflects_shipped_order_status"
SELLER_EMAIL="dashboard-shipped-${CASE_SUFFIX}@example.com"
SELLER_PASSWORD="SellerPass123!"
BUYER_EMAIL="dashboard-shipped-buyer-${CASE_SUFFIX}@example.com"
BUYER_PASSWORD="BuyerPass123!"
REGISTER_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.json"
REGISTER_STATUS_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.status"
BUYER_REGISTER_FILE="/tmp/${TEST_ID}_buyer_register_${CASE_SUFFIX}.json"
BUYER_REGISTER_STATUS_FILE="/tmp/${TEST_ID}_buyer_register_${CASE_SUFFIX}.status"
LOGIN_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.json"
LOGIN_STATUS_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.status"
PRODUCT_FILE="/tmp/${TEST_ID}_product_${CASE_SUFFIX}.json"
PRODUCT_STATUS_FILE="/tmp/${TEST_ID}_product_${CASE_SUFFIX}.status"
CHECKOUT_FILE="/tmp/${TEST_ID}_checkout_${CASE_SUFFIX}.json"
CHECKOUT_STATUS_FILE="/tmp/${TEST_ID}_checkout_${CASE_SUFFIX}.status"
SHIP_FILE="/tmp/${TEST_ID}_ship_${CASE_SUFFIX}.json"
SHIP_STATUS_FILE="/tmp/${TEST_ID}_ship_${CASE_SUFFIX}.status"
RESPONSE_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.status"
cleanup_files() {
  rm -f "$REGISTER_FILE" "$REGISTER_STATUS_FILE" "$BUYER_REGISTER_FILE" "$BUYER_REGISTER_STATUS_FILE" \
    "$LOGIN_FILE" "$LOGIN_STATUS_FILE" "$PRODUCT_FILE" "$PRODUCT_STATUS_FILE" \
    "$CHECKOUT_FILE" "$CHECKOUT_STATUS_FILE" "$SHIP_FILE" "$SHIP_STATUS_FILE" \
    "$RESPONSE_FILE" "$STATUS_FILE"
}
trap cleanup_files EXIT

# Given — create a paid order for the seller and mark it shipped through the public ship endpoint
curl -sS -o "$REGISTER_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"Shipment Shop ${CASE_SUFFIX}\",\"bio\":\"Fast fulfillment\"}" > "$REGISTER_STATUS_FILE"
[ "$(cat "$REGISTER_STATUS_FILE")" = "201" ]
psql "$DATABASE_URL" -c "UPDATE users SET status = 'ACTIVE' WHERE email = '${SELLER_EMAIL}';" >/dev/null

curl -sS -o "$BUYER_REGISTER_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${BUYER_EMAIL}\",\"password\":\"${BUYER_PASSWORD}\",\"role\":\"BUYER\"}" > "$BUYER_REGISTER_STATUS_FILE"
[ "$(cat "$BUYER_REGISTER_STATUS_FILE")" = "201" ]
BUYER_TOKEN="$(jq -r '.token' "$BUYER_REGISTER_FILE")"
[ "$BUYER_TOKEN" != "null" ]

curl -sS -o "$LOGIN_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/login" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\"}" > "$LOGIN_STATUS_FILE"
[ "$(cat "$LOGIN_STATUS_FILE")" = "200" ]
SELLER_TOKEN="$(jq -r '.token' "$LOGIN_FILE")"
[ "$SELLER_TOKEN" != "null" ]

curl -sS -o "$PRODUCT_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $SELLER_TOKEN" \
  --data "{\"title\":\"Shippable Vase ${CASE_SUFFIX}\",\"description\":\"Ceramic vase\",\"category\":\"HOME\",\"price_cents\":4200,\"stock_qty\":6,\"photos\":[\"https://example.com/vase-${CASE_SUFFIX}.jpg\"]}" > "$PRODUCT_STATUS_FILE"
[ "$(cat "$PRODUCT_STATUS_FILE")" = "201" ]
PRODUCT_ID="$(jq -r '.id' "$PRODUCT_FILE")"
[ "$PRODUCT_ID" != "null" ]

curl -sS -o "$CHECKOUT_FILE" -w '%{http_code}' -X POST "$BASE_URL/orders/checkout" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $BUYER_TOKEN" \
  --data "{\"items\":[{\"product_id\":\"${PRODUCT_ID}\",\"qty\":1}]}" > "$CHECKOUT_STATUS_FILE"
[ "$(cat "$CHECKOUT_STATUS_FILE")" = "201" ]
ORDER_ID="$(jq -r '.id' "$CHECKOUT_FILE")"
[ "$ORDER_ID" != "null" ]

curl -sS -o "$SHIP_FILE" -w '%{http_code}' -X POST "$BASE_URL/orders/${ORDER_ID}/ship" \
  -H "Authorization: Bearer $SELLER_TOKEN" > "$SHIP_STATUS_FILE"
[ "$(cat "$SHIP_STATUS_FILE")" = "200" ]

# When — request the dashboard
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X GET "$BASE_URL/seller/dashboard" \
  -H "Authorization: Bearer $SELLER_TOKEN" > "$STATUS_FILE"

# Then — assert the order item shows shipped status
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "200" ]
jq -e --arg product "Shippable Vase ${CASE_SUFFIX}" '
  ([.orders[]? | select(.product_title == $product and .order_status == "SHIPPED")] | length) == 1
' "$RESPONSE_FILE" >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:get_dashboard_reflects_shipped_order_status"

# Cleanup — remove order, product, buyer, and seller
psql "$DATABASE_URL" -c "
DELETE FROM order_items WHERE product_id = '${PRODUCT_ID}';
DELETE FROM orders WHERE id = '${ORDER_ID}';
DELETE FROM products WHERE id = '${PRODUCT_ID}';
DELETE FROM users WHERE email IN ('${BUYER_EMAIL}', '${SELLER_EMAIL}');
" >/dev/null
