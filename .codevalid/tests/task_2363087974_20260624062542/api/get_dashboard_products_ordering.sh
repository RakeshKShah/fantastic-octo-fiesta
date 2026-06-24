#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
TEST_ID="get_dashboard_products_ordering"
SELLER_EMAIL="dashboard-ordering-${CASE_SUFFIX}@example.com"
SELLER_PASSWORD="SellerPass123!"
REGISTER_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.json"
REGISTER_STATUS_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.status"
LOGIN_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.json"
LOGIN_STATUS_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.status"
OLDER_PRODUCT_FILE="/tmp/${TEST_ID}_older_${CASE_SUFFIX}.json"
OLDER_PRODUCT_STATUS_FILE="/tmp/${TEST_ID}_older_${CASE_SUFFIX}.status"
NEWER_PRODUCT_FILE="/tmp/${TEST_ID}_newer_${CASE_SUFFIX}.json"
NEWER_PRODUCT_STATUS_FILE="/tmp/${TEST_ID}_newer_${CASE_SUFFIX}.status"
RESPONSE_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.status"
cleanup_files() {
  rm -f "$REGISTER_FILE" "$REGISTER_STATUS_FILE" "$LOGIN_FILE" "$LOGIN_STATUS_FILE" \
    "$OLDER_PRODUCT_FILE" "$OLDER_PRODUCT_STATUS_FILE" "$NEWER_PRODUCT_FILE" "$NEWER_PRODUCT_STATUS_FILE" \
    "$RESPONSE_FILE" "$STATUS_FILE"
}
trap cleanup_files EXIT

# Given — create an active seller with two products and backdate one so ordering is deterministic
curl -sS -o "$REGISTER_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"Clothing Shop ${CASE_SUFFIX}\",\"bio\":\"Apparel\"}" > "$REGISTER_STATUS_FILE"
[ "$(cat "$REGISTER_STATUS_FILE")" = "201" ]
psql "$DATABASE_URL" -c "UPDATE users SET status = 'ACTIVE' WHERE email = '${SELLER_EMAIL}';" >/dev/null

curl -sS -o "$LOGIN_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/login" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\"}" > "$LOGIN_STATUS_FILE"
[ "$(cat "$LOGIN_STATUS_FILE")" = "200" ]
TOKEN="$(jq -r '.token' "$LOGIN_FILE")"
[ "$TOKEN" != "null" ]

curl -sS -o "$OLDER_PRODUCT_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN" \
  --data "{\"title\":\"Classic Tee ${CASE_SUFFIX}\",\"description\":\"Older product\",\"category\":\"CLOTHING\",\"price_cents\":2500,\"stock_qty\":5,\"photos\":[\"https://example.com/classic-${CASE_SUFFIX}.jpg\"]}" > "$OLDER_PRODUCT_STATUS_FILE"
[ "$(cat "$OLDER_PRODUCT_STATUS_FILE")" = "201" ]
OLDER_PRODUCT_ID="$(jq -r '.id' "$OLDER_PRODUCT_FILE")"
[ "$OLDER_PRODUCT_ID" != "null" ]

curl -sS -o "$NEWER_PRODUCT_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN" \
  --data "{\"title\":\"Limited Hoodie ${CASE_SUFFIX}\",\"description\":\"Newer product\",\"category\":\"CLOTHING\",\"price_cents\":5500,\"stock_qty\":3,\"photos\":[\"https://example.com/hoodie-${CASE_SUFFIX}.jpg\"]}" > "$NEWER_PRODUCT_STATUS_FILE"
[ "$(cat "$NEWER_PRODUCT_STATUS_FILE")" = "201" ]
NEWER_PRODUCT_ID="$(jq -r '.id' "$NEWER_PRODUCT_FILE")"
[ "$NEWER_PRODUCT_ID" != "null" ]

psql "$DATABASE_URL" -c "UPDATE products SET \"createdAt\" = TIMESTAMP '2023-06-01 08:00:00' WHERE id = '${OLDER_PRODUCT_ID}'; UPDATE products SET \"createdAt\" = TIMESTAMP '2024-04-01 12:00:00' WHERE id = '${NEWER_PRODUCT_ID}';" >/dev/null

# When — request the dashboard
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X GET "$BASE_URL/seller/dashboard" \
  -H "Authorization: Bearer $TOKEN" > "$STATUS_FILE"

# Then — assert products are ordered by createdAt descending
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "200" ]
jq -e --arg newer "Limited Hoodie ${CASE_SUFFIX}" --arg older "Classic Tee ${CASE_SUFFIX}" '
  (.products | length) >= 2 and
  .products[0].title == $newer and
  .products[1].title == $older
' "$RESPONSE_FILE" >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:get_dashboard_products_ordering"

# Cleanup — remove products and user
psql "$DATABASE_URL" -c "DELETE FROM products WHERE id IN ('${OLDER_PRODUCT_ID}', '${NEWER_PRODUCT_ID}'); DELETE FROM users WHERE email = '${SELLER_EMAIL}';" >/dev/null
