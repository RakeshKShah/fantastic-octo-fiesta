#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
TEST_ID="create_product_zero_stock_sold_out_status"
SELLER_EMAIL="seller-zero-stock-${CASE_SUFFIX}@example.com"
SELLER_PASSWORD="SellerPass123!"
STORE_NAME="Print Store ${CASE_SUFFIX}"
STORE_BIO="Limited editions ${CASE_SUFFIX}"
PRODUCT_TITLE="Limited Edition Print ${CASE_SUFFIX}"
REGISTER_RESPONSE_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.json"
REGISTER_STATUS_FILE="/tmp/${TEST_ID}_register_${CASE_SUFFIX}.status"
LOGIN_RESPONSE_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.json"
LOGIN_STATUS_FILE="/tmp/${TEST_ID}_login_${CASE_SUFFIX}.status"
RESPONSE_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.status"
PRODUCT_ID=""
cleanup_files() {
  rm -f "$REGISTER_RESPONSE_FILE" "$REGISTER_STATUS_FILE" "$LOGIN_RESPONSE_FILE" "$LOGIN_STATUS_FILE" "$RESPONSE_FILE" "$STATUS_FILE"
}
trap cleanup_files EXIT

# Given — create and activate a seller with a seller profile
curl -sS -o "$REGISTER_RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\",\"role\":\"SELLER\",\"storeName\":\"${STORE_NAME}\",\"bio\":\"${STORE_BIO}\"}" > "$REGISTER_STATUS_FILE"
[ "$(cat "$REGISTER_STATUS_FILE")" = "201" ]
psql "$DATABASE_URL" -c "UPDATE users SET status = 'ACTIVE' WHERE email = '${SELLER_EMAIL}';" >/dev/null

curl -sS -o "$LOGIN_RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/auth/login" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${SELLER_EMAIL}\",\"password\":\"${SELLER_PASSWORD}\"}" > "$LOGIN_STATUS_FILE"
[ "$(cat "$LOGIN_STATUS_FILE")" = "200" ]
TOKEN="$(jq -r '.token' "$LOGIN_RESPONSE_FILE")"
[ "$TOKEN" != "null" ]

# When — create a zero-stock product listing
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN" \
  --data "{\"title\":\"${PRODUCT_TITLE}\",\"description\":\"Artist signed print\",\"category\":\"ART\",\"price_cents\":25000,\"stock_qty\":0,\"photos\":[\"https://cdn.example.com/print.jpg\"]}" > "$STATUS_FILE"

# Then — assert SOLD_OUT status is assigned
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "201" ]
SELLER_PROFILE_ID="$(psql "$DATABASE_URL" -t -A -c "SELECT sp.id FROM seller_profiles sp JOIN users u ON u.id = sp.user_id WHERE u.email = '${SELLER_EMAIL}';")"
PRODUCT_ID="$(jq -r '.id' "$RESPONSE_FILE")"
[ -n "$SELLER_PROFILE_ID" ]
[ "$PRODUCT_ID" != "null" ]
jq -e --arg seller_id "$SELLER_PROFILE_ID" --arg title "$PRODUCT_TITLE" '.sellerId == $seller_id and .title == $title and .description == "Artist signed print" and .category == "ART" and .priceCents == 25000 and .stockQty == 0 and .status == "SOLD_OUT" and .visible == true and (.photos | length == 1) and .photos[0] == "https://cdn.example.com/print.jpg"' "$RESPONSE_FILE" >/dev/null
psql "$DATABASE_URL" -t -A -c "SELECT COUNT(*) FROM products WHERE id = '${PRODUCT_ID}' AND seller_id = '${SELLER_PROFILE_ID}' AND title = '${PRODUCT_TITLE}' AND price_cents = 25000 AND stock_qty = 0 AND status = 'SOLD_OUT' AND visible = true;" | grep -Fx '1' >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:create_product_zero_stock_sold_out_status"

# Cleanup — remove created product and seller records
psql "$DATABASE_URL" -c "DELETE FROM products WHERE id = '${PRODUCT_ID}'; DELETE FROM seller_profiles WHERE user_id IN (SELECT id FROM users WHERE email = '${SELLER_EMAIL}'); DELETE FROM users WHERE email = '${SELLER_EMAIL}';" >/dev/null
