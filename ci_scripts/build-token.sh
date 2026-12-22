#!/usr/bin/env bash
# Sourced by Scripts/app-store-connect.sh on Xcode Cloud only.
cloud_build_token() {
  local url=${ASC_BUILD_TOKEN_URL:-} secret=${ASC_BUILD_TOKEN_SECRET:-}
  local endpoint='^https://[A-Za-z0-9][-A-Za-z0-9.]*(:[0-9]+)?(/[A-Za-z0-9._~%/-]*)?$'
  if [[ ! "$url" =~ $endpoint ]]; then
    echo "Set ASC_BUILD_TOKEN_URL to an HTTPS endpoint without credentials, query or fragment." >&2
    return 1
  fi
  if [[ ! "$secret" =~ ^[A-Za-z0-9._~+/-]+=*$ ]]; then
    echo "Set ASC_BUILD_TOKEN_SECRET to the issuer's bearer credential in Xcode Cloud Secrets." >&2
    return 1
  fi

  # Never follow redirects or put either credential in argv. Apple verifies the
  # signature. Reject broader scopes and stale tokens before contacting Apple.
  if ! printf 'Authorization: Bearer %s\n' "$secret" |
    curl --disable --proto '=https' --fail --silent --show-error --max-time 20 \
      --request POST --header @- "$url" |
    jq -ers --arg scope "GET /v1/builds?filter[app]=$ASC_APP_ID" '
      def decode: gsub("-"; "+") | gsub("_"; "/") | @base64d | fromjson;
      select(length == 1) | .[0].token
      | select(test("^[A-Za-z0-9_-]+[.][A-Za-z0-9_-]+[.][A-Za-z0-9_-]+$"))
      | split(".") as $parts
      | select(($parts[0] | decode).alg == "ES256")
      | ($parts[1] | decode) as $claims
      | select($claims.aud == "appstoreconnect-v1" and $claims.scope == [$scope])
      | select(($claims.iat | type) == "number" and ($claims.exp | type) == "number")
      | select($claims.iat <= now and $claims.exp > now and $claims.exp - $claims.iat <= 1200)
    ' 2>/dev/null; then
    echo "Could not obtain a valid short-lived token scoped to this app's GET /v1/builds." >&2
    return 1
  fi
}
