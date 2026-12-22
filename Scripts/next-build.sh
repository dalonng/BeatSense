#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

for name in ASC_APP_ID ASC_ISSUER_ID ASC_KEY_ID ASC_PRIVATE_KEY_PATH; do
  [[ -n "${!name:-}" ]] && continue
  # A direct invocation may be outside an activated mise shell. Load the project environment once.
  if [[ "${1:-}" != --with-mise && ( -f .env || -f .env.local ) ]]; then
    exec mise exec -- ./Scripts/next-build.sh --with-mise
  fi
  echo "Set $name in .env." >&2
  exit 1
done

if [[ ! "$ASC_APP_ID" =~ ^[0-9]+$ || ! "$ASC_KEY_ID" =~ ^[A-Za-z0-9]+$ ]]; then
  echo "Expected a numeric ASC_APP_ID and an alphanumeric ASC_KEY_ID." >&2
  exit 1
fi
if [[ ! -f "$ASC_PRIVATE_KEY_PATH" || ! -r "$ASC_PRIVATE_KEY_PATH" ]]; then
  echo "ASC_PRIVATE_KEY_PATH must point to a readable .p8 file. Relative paths start at the repository root." >&2
  exit 1
fi

# Xcode 27 writes the token and its banner to stderr. Keep both out of logs and argv.
if ! token=$(xcrun altool --generate-jwt --api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID" \
  --p8-file-path "$ASC_PRIVATE_KEY_PATH" 2>&1 | grep -E '^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$'); then
  echo "altool could not generate a token. Check the App Store Connect team API key." >&2
  exit 1
fi

printf 'Authorization: Bearer %s\n' "$token" |
  curl --disable --fail --silent --show-error --max-time 30 --header @- \
    "https://api.appstoreconnect.apple.com/v1/builds?filter%5Bapp%5D=$ASC_APP_ID&sort=-uploadedDate&limit=1" |
  jq -er '
    if (.data | type) != "array" then error("Invalid App Store Connect builds response")
    elif .data == [] then "1"
    else
      .data[0].attributes.version
      | if test("^[0-9]+([.][0-9]+){0,2}$") then
          split(".") | .[-1] |= (tonumber + 1 | tostring) | join(".")
        else error("Invalid App Store Connect build number") end
    end'
