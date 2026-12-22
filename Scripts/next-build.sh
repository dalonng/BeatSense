#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

if [[ "${CI_XCODE_CLOUD:-}" != TRUE ]]; then
  for name in ASC_APP_ID ASC_ISSUER_ID ASC_KEY_ID ASC_PRIVATE_KEY_PATH; do
    [[ -n "${!name:-}" ]] && continue
    # A direct invocation may be outside an activated mise shell. Load the project environment once.
    if [[ "${1:-}" != --with-mise && ( -f .env || -f .env.local ) ]]; then
      exec mise exec -- ./Scripts/next-build.sh --with-mise
    fi
    echo "Set $name in .env." >&2
    exit 1
  done
fi

source ./Scripts/app-store-connect.sh

app_store_connect_get "builds?filter%5Bapp%5D=$ASC_APP_ID&sort=-uploadedDate&limit=1" |
  jq -er '
    if (.data | type) != "array" then error("Invalid App Store Connect builds response")
    elif .data == [] then "1"
    else
      .data[0].attributes.version
      | if test("^[0-9]+([.][0-9]+){0,2}$") then
          split(".") | .[-1] |= (tonumber + 1 | tostring) | join(".")
        else error("Invalid App Store Connect build number") end
    end'
