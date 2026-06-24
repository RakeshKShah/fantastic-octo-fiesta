#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
RESPONSE_FILE="/tmp/invalid_auth_token_response_$$.json"
STATUS_FILE="/tmp/invalid_auth_token_status_$$.txt"
trap 'rm -f "$RESPONSE_FILE" "$STATUS_FILE"' EXIT

# Given
ORDER_ID="invalid-auth-order-$$"
INVALID_TOKEN="invalid_token_string"

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' -X POST \
  "$BASE_URL/orders/${ORDER_ID}/ship" \
  -H "Authorization: Bearer ${INVALID_TOKEN}" > "$STATUS_FILE"

# Then
[ "$(cat "$STATUS_FILE")" = "401" ]
jq -e '.error == "Invalid token"' "$RESPONSE_FILE" >/dev/null

echo "CODEVALID_TEST_ASSERTION_OK:invalid_auth_token"

# Cleanup
# No persistent side effects were created.
