#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
TEST_ID="get_dashboard_order_item_limit_and_earliest_excluded"
SELLER_EMAIL="dashboard-limit-${CASE_SUFFIX}@example.com"
SELLER_PASSWORD="SellerPass123!"
BUYER_PASSWORD="BuyerPass123!"
REGISTER_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.json"
REGISTER_STATUS_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.status"
LOGIN_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.json"
LOGIN_STATUS_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.status"
PRODUCT_FILE="/tmp/${TEST_ID}_product_${CASE_SUFFIX}.json"
PRODUCT_STATUS_FILE="/tmp/${TEST_ID}_product_${CASE_SUFFIX}.status"
BUYER_FILE="/tmp/${TEST_ID}_buyer_${CASE_SUFFIX}.json"
BUYER_STATUS_FILE="/tmp/${TEST_ID}_buyer_${CASE_SUFFIX}.status"
CHECKOUT_FILE="/tmp/${TEST_ID}_checkout_${CASE_SUFFIX}.json"
CHECKOUT_STATUS_FILE="/tmp/${TEST_ID}_checkout_${CASE_SUFFIX}.status"
RESPONSE_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.status"
cleanup_files() {
  rm -f "$REGISTER_FILE" "$REGISTER_STATUS_FILE" "$LOGIN_FILE" "$LOGIN_STATUS_FILE" \
    "$PRODUCT_FILE" "$PRODUCT_STATUS_FILE" "$BUYER_FILE" "$BUYER_STATUS_FILE" \
    "$CHECKOUT_FILE" "$CHECKOUT_STATUS_FILE" "$RESPONSE_FILE" "$STATUS_FILE"
}
trap cleanup_files EXIT

# Given — create seller, one product, and 55 paid orders with controlled timestamps
curl -sS -o "$REGISTER_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"High Volume Shop ${CASE_SUFFIX}\",\"bio\":\"Bulk orders\"}" > "$REGISTER_STATUS_FILE"
[ "$(cat "$REGISTER_STATUS_FILE")" = "201" ]
psql "$DATABASE_URL" -c "UPDATE users SET status = 'ACTIVE' WHERE email = '${SELLER_EMAIL}';" >/dev/null

curl -sS -o "$LOGIN_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/login" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\"}" > "$LOGIN_STATUS_FILE"
[ "$(cat "$LOGIN_STATUS_FILE")" = "200" ]
SELLER_TOKEN="$(jq -r '.token' "$LOGIN_FILE")"
[ "$SELLER_TOKEN" != "null" ]

curl -sS -o "$PRODUCT_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $SELLER_TOKEN" \
  --data "{\"title\":\"Bulk Item ${CASE_SUFFIX}\",\"description\":\"Single SKU for many orders\",\"category\":\"MISC\",\"price_cents\":1000,\"stock_qty\":100,\"photos\":[\"https://example.com/bulk-${CASE_SUFFIX}.jpg\"]}" > "$PRODUCT_STATUS_FILE"
[ "$(cat "$PRODUCT_STATUS_FILE")" = "201" ]
PRODUCT_ID="$(jq -r '.id' "$PRODUCT_FILE")"
[ "$PRODUCT_ID" != "null" ]

i=1
while [ "$i" -le 55 ]; do
  BUYER_EMAIL="dashboard-limit-buyer-${CASE_SUFFIX}-${i}@example.com"
  curl -sS -o "$BUYER_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
    -H 'Content-Type: application/json' \
    --data "{\"email\":\"${BUYER_EMAIL}\",\"password\":\"${BUYER_PASSWORD}\",\"role\":\"BUYER\"}" > "$BUYER_STATUS_FILE"
  [ "$(cat "$BUYER_STATUS_FILE")" = "201" ]
  BUYER_TOKEN="$(jq -r '.token' "$BUYER_FILE")"
  [ "$BUYER_TOKEN" != "null" ]

  curl -sS -o "$CHECKOUT_FILE" -w '%{http_code}' -X POST "$BASE_URL/orders/checkout" \
    -H 'Content-Type: application/json' \
    -H "Authorization: Bearer $BUYER_TOKEN" \
    --data "{\"items\":[{\"product_id\":\"${PRODUCT_ID}\",\"qty\":1}]}" > "$CHECKOUT_STATUS_FILE"
  [ "$(cat "$CHECKOUT_STATUS_FILE")" = "201" ]
  ORDER_ID="$(jq -r '.id' "$CHECKOUT_FILE")"
  [ "$ORDER_ID" != "null" ]

  DAY_PADDED="$(printf '%02d' "$i")"
  psql "$DATABASE_URL" -c "UPDATE orders SET \"createdAt\" = TIMESTAMP '2024-01-${DAY_PADDED} 10:00:00' WHERE id = '${ORDER_ID}';" >/dev/null
  i=$((i + 1))
done

# When — request the dashboard
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X GET "$BASE_URL/seller/dashboard" \
  -H "Authorization: Bearer $SELLER_TOKEN" > "$STATUS_FILE"

# Then — assert only the 50 most recent order items are returned and earliest five are excluded
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "200" ]
jq -e '
  (.orders | length) == 50 and
  .total_earnings_cents == 45000 and
  (.orders[0].buyer_email | contains("-55@")) and
  (.orders[49].buyer_email | contains("-06@")) and
  ([.orders[] | select(.buyer_email | contains("-01@") or contains("-02@") or contains("-03@") or contains("-04@") or contains("-05@"))] | length) == 0
' "$RESPONSE_FILE" >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:get_dashboard_order_item_limit_and_earliest_excluded"

# Cleanup — remove orders, product, and users
psql "$DATABASE_URL" -c "
DELETE FROM order_items WHERE product_id = '${PRODUCT_ID}';
DELETE FROM orders WHERE buyer_id IN (SELECT id FROM users WHERE email LIKE 'dashboard-limit-buyer-${CASE_SUFFIX}-%@example.com');
DELETE FROM products WHERE id = '${PRODUCT_ID}';
DELETE FROM users WHERE email LIKE 'dashboard-limit-buyer-${CASE_SUFFIX}-%@example.com' OR email = '${SELLER_EMAIL}';
" >/dev/null
