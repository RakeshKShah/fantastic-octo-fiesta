#!/usr/bin/env sh
set -eu
BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-postgresql://app:app@toxiproxy:5432/appdb}"
CASE_SUFFIX="$(date +%s)-$$"
EMAIL="existing-${CASE_SUFFIX}@example.com"
RESPONSE_FILE="/tmp/signup_duplicate_email_${CASE_SUFFIX}.json"
STATUS_FILE="/tmp/signup_duplicate_email_${CASE_SUFFIX}.status"
SEED_FILE="/tmp/signup_duplicate_email_seed_${CASE_SUFFIX}.json"
cleanup_files() { rm -f "$RESPONSE_FILE" "$STATUS_FILE" "$SEED_FILE"; }
trap cleanup_files EXIT

# Given
psql "$DATABASE_URL" -c "DELETE FROM seller_profiles WHERE user_id IN (SELECT id FROM users WHERE email = '${EMAIL}');" >/dev/null
psql "$DATABASE_URL" -c "DELETE FROM users WHERE email = '${EMAIL}';" >/dev/null
FIRST_STATUS="$(curl -sS -o "$SEED_FILE" -w '%{http_code}' \
  -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${EMAIL}\",\"password\":\"SeedPass!11\",\"role\":\"BUYER\"}")"
[ "$FIRST_STATUS" = "201" ]

# When
curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' \
  -X POST "$BASE_URL/auth/register" \
  -H 'Content-Type: application/json' \
  --data "{\"email\":\"${EMAIL}\",\"password\":\"AnotherPass!11\",\"role\":\"SELLER\"}" > "$STATUS_FILE"

# Then
STATUS="$(cat "$STATUS_FILE")"
[ "$STATUS" = "400" ]
grep -F '"error":"Email already registered"' "$RESPONSE_FILE" >/dev/null
USER_COUNT="$(psql "$DATABASE_URL" -t -A -c "SELECT COUNT(*) FROM users WHERE email = '${EMAIL}';")"
[ "$USER_COUNT" = "1" ]
SELLER_PROFILE_COUNT="$(psql "$DATABASE_URL" -t -A -c "SELECT COUNT(*) FROM seller_profiles sp JOIN users u ON u.id = sp.user_id WHERE u.email = '${EMAIL}';")"
[ "$SELLER_PROFILE_COUNT" = "0" ]

echo "CODEVALID_TEST_ASSERTION_OK:signup_duplicate_email"

# Cleanup
psql "$DATABASE_URL" -c "DELETE FROM seller_profiles WHERE user_id IN (SELECT id FROM users WHERE email = '${EMAIL}');" >/dev/null
psql "$DATABASE_URL" -c "DELETE FROM users WHERE email = '${EMAIL}';" >/dev/null
