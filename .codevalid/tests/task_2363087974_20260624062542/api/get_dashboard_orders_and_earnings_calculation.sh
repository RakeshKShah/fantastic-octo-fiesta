#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
TEST_ID="get_dashboard_orders_and_earnings_calculation"
SELLER_EMAIL="dashboard-multi-${CASE_SUFFIX}@example.com"
SELLER_PASSWORD="SellerPass123!"
BUYER_A_EMAIL="jane.doe+${CASE_SUFFIX}@example.com"
BUYER_B_EMAIL="john.doe+${CASE_SUFFIX}@example.com"
BUYER_PASSWORD="BuyerPass123!"
STORE_NAME="Tech Gadgets ${CASE_SUFFIX}"
REGISTER_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.json"
REGISTER_STATUS_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.status"
LOGIN_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.json"
LOGIN_STATUS_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.status"
PRODUCT_A_FILE="/tmp/${TEST_ID}_product_a_${CASE_SUFFIX}.json"
PRODUCT_A_STATUS_FILE="/tmp/${TEST_ID}_product_a_${CASE_SUFFIX}.status"
PRODUCT_B_FILE="/tmp/${TEST_ID}_product_b_${CASE_SUFFIX}.json"
PRODUCT_B_STATUS_FILE="/tmp/${TEST_ID}_product_b_${CASE_SUFFIX}.status"
BUYER_A_FILE="/tmp/${TEST_ID}_buyer_a_${CASE_SUFFIX}.json"
BUYER_A_STATUS_FILE="/tmp/${TEST_ID}_buyer_a_${CASE_SUFFIX}.status"
BUYER_B_FILE="/tmp/${TEST_ID}_buyer_b_${CASE_SUFFIX}.json"
BUYER_B_STATUS_FILE="/tmp/${TEST_ID}_buyer_b_${CASE_SUFFIX}.status"
CHECKOUT_A_FILE="/tmp/${TEST_ID}_checkout_a_${CASE_SUFFIX}.json"
CHECKOUT_A_STATUS_FILE="/tmp/${TEST_ID}_checkout_a_${CASE_SUFFIX}.status"
CHECKOUT_B_FILE="/tmp/${TEST_ID}_checkout_b_${CASE_SUFFIX}.json"
CHECKOUT_B_STATUS_FILE="/tmp/${TEST_ID}_checkout_b_${CASE_SUFFIX}.status"
RESPONSE_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.status"
cleanup_files() {
  rm -f "$REGISTER_FILE" "$REGISTER_STATUS_FILE" "$LOGIN_FILE" "$LOGIN_STATUS_FILE" \
    "$PRODUCT_A_FILE" "$PRODUCT_A_STATUS_FILE" "$PRODUCT_B_FILE" "$PRODUCT_B_STATUS_FILE" \
    "$BUYER_A_FILE" "$BUYER_A_STATUS_FILE" "$BUYER_B_FILE" "$BUYER_B_STATUS_FILE" \
    "$CHECKOUT_A_FILE" "$CHECKOUT_A_STATUS_FILE" "$CHECKOUT_B_FILE" "$CHECKOUT_B_STATUS_FILE" \
    "$RESPONSE_FILE" "$STATUS_FILE"
}
trap cleanup_files EXIT

# Given — create active seller with two paid order items totaling 4500 seller payout cents
curl -sS -o "$REGISTER_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_NAME}\",\"bio\":\"Latest electronics\"}" > "$REGISTER_STATUS_FILE"
[ "$(cat "$REGISTER_STATUS_FILE")" = "201" ]
psql "$DATABASE_URL" -c "UPDATE users SET status = 'ACTIVE' WHERE email = '${SELLER_EMAIL}';" >/dev/null

curl -sS -o "$LOGIN_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/login" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\"}" > "$LOGIN_STATUS_FILE"
[ "$(cat "$LOGIN_STATUS_FILE")" = "200" ]
SELLER_TOKEN="$(jq -r '.token' "$LOGIN_FILE")"
[ "$SELLER_TOKEN" != "null" ]

curl -sS -o "$PRODUCT_A_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $SELLER_TOKEN" \
  --data "{\"title\":\"Wireless Speaker ${CASE_SUFFIX}\",\"description\":\"Portable audio\",\"category\":\"ELECTRONICS\",\"price_cents\":3333,\"stock_qty\":4,\"photos\":[\"https://example.com/speaker-${CASE_SUFFIX}.jpg\"]}" > "$PRODUCT_A_STATUS_FILE"
[ "$(cat "$PRODUCT_A_STATUS_FILE")" = "201" ]
PRODUCT_A_ID="$(jq -r '.id' "$PRODUCT_A_FILE")"
[ "$PRODUCT_A_ID" != "null" ]

curl -sS -o "$PRODUCT_B_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $SELLER_TOKEN" \
  --data "{\"title\":\"USB Hub ${CASE_SUFFIX}\",\"description\":\"Multi-port hub\",\"category\":\"ELECTRONICS\",\"price_cents\":1667,\"stock_qty\":4,\"photos\":[\"https://example.com/hub-${CASE_SUFFIX}.jpg\"]}" > "$PRODUCT_B_STATUS_FILE"
[ "$(cat "$PRODUCT_B_STATUS_FILE")" = "201" ]
PRODUCT_B_ID="$(jq -r '.id' "$PRODUCT_B_FILE")"
[ "$PRODUCT_B_ID" != "null" ]

curl -sS -o "$BUYER_A_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${BUYER_A_EMAIL}\",\"password\":\"${BUYER_PASSWORD}\",\"role\":\"BUYER\"}" > "$BUYER_A_STATUS_FILE"
[ "$(cat "$BUYER_A_STATUS_FILE")" = "201" ]
BUYER_A_TOKEN="$(jq -r '.token' "$BUYER_A_FILE")"
[ "$BUYER_A_TOKEN" != "null" ]

curl -sS -o "$BUYER_B_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${BUYER_B_EMAIL}\",\"password\":\"${BUYER_PASSWORD}\",\"role\":\"BUYER\"}" > "$BUYER_B_STATUS_FILE"
[ "$(cat "$BUYER_B_STATUS_FILE")" = "201" ]
BUYER_B_TOKEN="$(jq -r '.token' "$BUYER_B_FILE")"
[ "$BUYER_B_TOKEN" != "null" ]

curl -sS -o "$CHECKOUT_A_FILE" -w '%{http_code}' -X POST "$BASE_URL/orders/checkout" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $BUYER_A_TOKEN" \
  --data "{\"items\":[{\"product_id\":\"${PRODUCT_A_ID}\",\"qty\":1}]}" > "$CHECKOUT_A_STATUS_FILE"
[ "$(cat "$CHECKOUT_A_STATUS_FILE")" = "201" ]

curl -sS -o "$CHECKOUT_B_FILE" -w '%{http_code}' -X POST "$BASE_URL/orders/checkout" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $BUYER_B_TOKEN" \
  --data "{\"items\":[{\"product_id\":\"${PRODUCT_B_ID}\",\"qty\":1}]}" > "$CHECKOUT_B_STATUS_FILE"
[ "$(cat "$CHECKOUT_B_STATUS_FILE")" = "201" ]

# When — request the dashboard
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X GET "$BASE_URL/seller/dashboard" \
  -H "Authorization: Bearer $SELLER_TOKEN" > "$STATUS_FILE"

# Then — assert recent orders list and correct total earnings calculation
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "200" ]
jq -e --arg jane "${BUYER_A_EMAIL}" --arg speaker "Wireless Speaker ${CASE_SUFFIX}" --arg hub "USB Hub ${CASE_SUFFIX}" '
  ([.orders[]? | select(.product_title == $speaker and .buyer_email == $jane and .seller_payout_cents == 3000 and .order_status == "PAID")] | length) == 1 and
  ([.orders[]? | select(.product_title == $hub and .seller_payout_cents == 1500 and .order_status == "PAID")] | length) == 1 and
  .total_earnings_cents == 4500 and
  ([.orders[]? | has("order_id") and has("product_title") and has("qty") and has("buyer_email") and has("order_status") and has("seller_payout_cents") and has("created_at")] | all)
' "$RESPONSE_FILE" >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:get_dashboard_orders_and_earnings_calculation"

# Cleanup — remove orders, products, and users
psql "$DATABASE_URL" -c "
DELETE FROM order_items WHERE product_id IN ('${PRODUCT_A_ID}', '${PRODUCT_B_ID}');
DELETE FROM orders WHERE buyer_id IN (SELECT id FROM users WHERE email IN ('${BUYER_A_EMAIL}', '${BUYER_B_EMAIL}'));
DELETE FROM products WHERE id IN ('${PRODUCT_A_ID}', '${PRODUCT_B_ID}');
DELETE FROM users WHERE email IN ('${BUYER_A_EMAIL}', '${BUYER_B_EMAIL}', '${SELLER_EMAIL}');
" >/dev/null
