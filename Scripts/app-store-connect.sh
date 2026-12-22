#!/usr/bin/env bash
# Sourced by both TestFlight scripts from the repository root.
if [[ ! "$ASC_APP_ID" =~ ^[0-9]+$ || ! "$ASC_KEY_ID" =~ ^[A-Za-z0-9]+$ ]]; then
  echo "Expected a numeric ASC_APP_ID and an alphanumeric ASC_KEY_ID." >&2
  exit 1
fi
if [[ ! -f "$ASC_PRIVATE_KEY_PATH" || ! -r "$ASC_PRIVATE_KEY_PATH" ]]; then
  echo "ASC_PRIVATE_KEY_PATH must point to a readable .p8 file. Relative paths start at the repository root." >&2
  exit 1
fi

app_store_connect_get() {
  local token
  # Issue a fresh JWT per request because processing can outlast a single token.
  # Xcode 27 writes the token and its banner to stderr. Keep both out of logs and argv.
  if ! token=$(xcrun altool --generate-jwt --api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID" \
    --p8-file-path "$ASC_PRIVATE_KEY_PATH" 2>&1 | grep -E '^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$'); then
    echo "altool could not generate a token. Check the App Store Connect team API key." >&2
    exit 1
  fi

  printf 'Authorization: Bearer %s\n' "$token" |
    curl --disable --fail --silent --show-error --max-time 30 --retry 2 --retry-max-time 60 \
      --header @- "https://api.appstoreconnect.apple.com/v1/$1"
}
