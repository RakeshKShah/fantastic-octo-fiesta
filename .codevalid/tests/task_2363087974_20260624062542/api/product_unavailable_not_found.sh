#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
BUYER_EMAIL="buyer-${CASE_SUFFIX}@example.com"
PASSWORD='Pass12345!'
RESPONSE_FILE="/tmp/product_unavailable_not_found_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/product_unavailable_not_found_${CASE_SUFFIX}.status"
cleanup() {
  psql "$DATABASE_URL" -c "DELETE FROM users WHERE email='${BUYER_EMAIL}';" >/dev/null
  rm -f "$RESPONSE_FILE" "$STATUS_FILE"
}
trap cleanup EXIT

# Given
BUYER_TOKEN="$(curl -sS -X POST "$BASE_URL/auth/register" -H 'Content-Type: application/json' --data "{\"email\":\"${BUYER_EMAIL}\",\"password\":\"${PASSWORD}\",\"role\":\"BUYER\"}" | jq -r '.token')"
[ "$BUYER_TOKEN" != "null" ]

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/orders/checkout" -H "Authorization: Bearer ${BUYER_TOKEN}" -H 'Content-Type: application/json' --data '{"items":[{"product_id":"prod-nonexistent","qty":1}]}' > "$STATUS_FILE"

# Then
[ "$(cat "$STATUS_FILE")" = "400" ]
jq -e '.error == "Product prod-nonexistent unavailable"' "$RESPONSE_FILE" >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:product_unavailable_not_found"

# Cleanup
:
