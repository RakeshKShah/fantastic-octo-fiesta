#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
TEST_ID="seller_creates_product_zero_stock_sold_out"
SELLER_EMAIL="seller-zero-stock-${CASE_SUFFIX}@example.com"
SELLER_PASSWORD="SellerPass123!"
PRODUCT_TITLE="Limited Edition Mug ${CASE_SUFFIX}"
RESPONSE_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.status"
LOGIN_RESPONSE_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.json"
LOGIN_STATUS_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.status"
PRODUCT_ID=""
cleanup_files() {
  rm -f "$RESPONSE_FILE" "$STATUS_FILE" "$LOGIN_RESPONSE_FILE" "$LOGIN_STATUS_FILE"
}
trap cleanup_files EXIT

# Given — create and approve a seller
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"Zero Stock Shop ${CASE_SUFFIX}\",\"bio\":\"Zero stock bio\"}" > "$STATUS_FILE"
[ "$(cat "$STATUS_FILE")" = "201" ]
psql "$DATABASE_URL" -c "UPDATE users SET status = 'ACTIVE' WHERE email = '${SELLER_EMAIL}';" >/dev/null
curl -sS -o "$LOGIN_RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/login" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\"}" > "$LOGIN_STATUS_FILE"
[ "$(cat "$LOGIN_STATUS_FILE")" = "200" ]
TOKEN="$(jq -r '.token' "$LOGIN_RESPONSE_FILE")"
[ "$TOKEN" != "null" ]

# When — create a zero-stock product
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN" \
  --data "{\"title\":\"${PRODUCT_TITLE}\",\"description\":\"Ceramic mug\",\"category\":\"HOME\",\"price_cents\":1999,\"stock_qty\":0,\"photos\":[\"https://cdn.example.com/mug1.jpg\"]}" > "$STATUS_FILE"

# Then — assert SOLD_OUT status
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "201" ]
SELLER_PROFILE_ID="$(psql "$DATABASE_URL" -t -A -c "SELECT sp.id FROM seller_profiles sp JOIN users u ON u.id = sp.user_id WHERE u.email = '${SELLER_EMAIL}';")"
PRODUCT_ID="$(jq -r '.id' "$RESPONSE_FILE")"
[ -n "$SELLER_PROFILE_ID" ]
[ "$PRODUCT_ID" != "null" ]
jq -e --arg seller_id "$SELLER_PROFILE_ID" --arg title "$PRODUCT_TITLE" '.sellerId == $seller_id and .title == $title and .description == "Ceramic mug" and .category == "HOME" and .priceCents == 1999 and .stockQty == 0 and .status == "SOLD_OUT" and .visible == true and (.photos | length == 1) and .photos[0] == "https://cdn.example.com/mug1.jpg"' "$RESPONSE_FILE" >/dev/null
psql "$DATABASE_URL" -t -A -c "SELECT COUNT(*) FROM products WHERE id = '${PRODUCT_ID}' AND status = 'SOLD_OUT' AND stock_qty = 0;" | grep -Fx '1' >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:seller_creates_product_zero_stock_sold_out"

# Cleanup — remove created data
psql "$DATABASE_URL" -c "DELETE FROM products WHERE id = '${PRODUCT_ID}'; DELETE FROM seller_profiles WHERE user_id IN (SELECT id FROM users WHERE email = '${SELLER_EMAIL}'); DELETE FROM users WHERE email = '${SELLER_EMAIL}';" >/dev/null
