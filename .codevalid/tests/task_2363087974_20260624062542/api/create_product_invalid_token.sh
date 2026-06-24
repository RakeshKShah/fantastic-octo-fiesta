#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
CASE_SUFFIX="$(date +%s)-$$"
TEST_ID="create_product_invalid_token"
RESPONSE_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/${TEST_ID}_${CASE_SUFFIX}.status"
cleanup_files() {
  rm -f "$RESPONSE_FILE" "$STATUS_FILE"
}
trap cleanup_files EXIT

# Given — an invalid JWT token string is prepared
INVALID_TOKEN='invalid.token.here'

# When — attempt product creation with malformed token
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST "$BASE_URL/products" \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $INVALID_TOKEN" \
  --data '{"title":"Any Product","description":"Description","category":"ELECTRONICS","price_cents":1000,"stock_qty":10,"photos":[]}' > "$STATUS_FILE"

# Then — assert Invalid token response
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "401" ]
jq -e '.error == "Invalid token"' "$RESPONSE_FILE" >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:create_product_invalid_token"

# Cleanup — stateless test; nothing to remove
