#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
TEST_ID="get_dashboard_reflects_created_product"
SELLER_EMAIL="dashboard-product-${CASE_SUFFIX}@example.com"
SELLER_PASSWORD="SellerPass123!"
PRODUCT_TITLE="Canvas Tote ${CASE_SUFFIX}"
REGISTER_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.json"
REGISTER_STATUS_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.status"
LOGIN_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.json"
LOGIN_STATUS_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.status"
PRODUCT_FILE="/tmp/${TEST_ID}_product_${CASE_SUFFIX}.json"
PRODUCT_STATUS_FILE="/tmp/${TEST_ID}_product_${CASE_SUFFIX}.status"
RESPONSE_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.status"
cleanup_files() {
  rm -f "$REGISTER_FILE" "$REGISTER_STATUS_FILE" "$LOGIN_FILE" "$LOGIN_STATUS_FILE" "$PRODUCT_FILE" "$PRODUCT_STATUS_FILE" "$RESPONSE_FILE" "$STATUS_FILE"
}
trap cleanup_files EXIT

# Given — create active seller and create a product listing via the public product endpoint
curl -sS -o "$REGISTER_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"Bags Shop ${CASE_SUFFIX}\",\"bio\":\"Reusable carryalls\"}" > "$REGISTER_STATUS_FILE"
[ "$(cat "$REGISTER_STATUS_FILE")" = "201" ]
psql "$DATABASE_URL" -c "UPDATE users SET status = 'ACTIVE' WHERE email = '${SELLER_EMAIL}';" >/dev/null

curl -sS -o "$LOGIN_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/login" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\"}" > "$LOGIN_STATUS_FILE"
[ "$(cat "$LOGIN_STATUS_FILE")" = "200" ]
TOKEN="$(jq -r '.token' "$LOGIN_FILE")"
[ "$TOKEN" != "null" ]

curl -sS -o "$PRODUCT_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN" \
  --data "{\"title\":\"${PRODUCT_TITLE}\",\"description\":\"Durable market tote\",\"category\":\"HOME\",\"price_cents\":1500,\"stock_qty\":10,\"photos\":[\"https://example.com/tote-${CASE_SUFFIX}.jpg\"]}" > "$PRODUCT_STATUS_FILE"
[ "$(cat "$PRODUCT_STATUS_FILE")" = "201" ]
PRODUCT_ID="$(jq -r '.id' "$PRODUCT_FILE")"
[ "$PRODUCT_ID" != "null" ]

# When — request the dashboard
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X GET "$BASE_URL/seller/dashboard" \
  -H "Authorization: Bearer $TOKEN" > "$STATUS_FILE"

# Then — assert newly created product appears with expected price and stock
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "200" ]
jq -e --arg product "$PRODUCT_TITLE" '
  ([.products[]? | select(.title == $product and .priceCents == 1500 and .stockQty == 10)] | length) == 1
' "$RESPONSE_FILE" >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:get_dashboard_reflects_created_product"

# Cleanup — remove product and seller
psql "$DATABASE_URL" -c "DELETE FROM products WHERE id = '${PRODUCT_ID}'; DELETE FROM users WHERE email = '${SELLER_EMAIL}';" >/dev/null
