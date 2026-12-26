#!/usr/bin/env bash
# Sourced by the TestFlight scripts and upload recipe from the repository root.
if [[ ! "${ASC_APP_ID:-}" =~ ^[0-9]+$ ]]; then
  echo "Expected a numeric ASC_APP_ID." >&2
  exit 1
fi
if [[ ! "${ASC_KEY_ID:-}" =~ ^[A-Za-z0-9]+$ ]]; then
  echo "Expected an alphanumeric ASC_KEY_ID." >&2
  exit 1
elif [[ ! -f "$ASC_PRIVATE_KEY_PATH" || ! -r "$ASC_PRIVATE_KEY_PATH" ]]; then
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

# Xcode can create an AWAITING_UPLOAD record during export. Transporter can then
# create a separate delivery for the same build. The placeholder sorts first
# by descending uploadedDate because its date is null.
build_upload_status() {
  local version=$1 build=$2 previous_failures=${3:-[]} path
  local pattern='^[0-9]+([.][0-9]+){0,2}$'
  if [[ ! "$version" =~ $pattern || ! "$build" =~ $pattern ]]; then
    echo "Expected numeric version and build strings." >&2
    return 1
  fi

  path="apps/$ASC_APP_ID/buildUploads?filter%5Bplatform%5D=IOS"
  path+="&filter%5BcfBundleShortVersionString%5D=$version&filter%5BcfBundleVersion%5D=$build"
  path+="&limit=200&include=build&fields%5Bbuilds%5D=processingState,version"
  app_store_connect_get "$path" | jq -ce \
    --arg version "$version" --arg build "$build" --argjson previous "$previous_failures" '
    def delivery_state($included):
      .attributes as $upload
      | if $upload.platform != "IOS" or $upload.cfBundleShortVersionString != $version or $upload.cfBundleVersion != $build
        then error("Unexpected build upload")
        elif $upload.state.state == "FAILED" and ((.id | type) != "string" or .id == "") then
          error("Missing failed upload ID")
        elif $upload.state.state == "COMPLETE" then
          .relationships.build.data.id as $id
          | first($included[]? | select(.type == "builds" and $id and .id == $id and .attributes.version == $build)
            | .attributes.processingState) // "NOT_VISIBLE"
          | if IN("VALID", "INVALID", "PROCESSING", "NOT_VISIBLE") then . else error("Unknown build state") end
        elif $upload.state.state | IN("PROCESSING", "FAILED", "AWAITING_UPLOAD") then $upload.state.state
        else error("Unknown build upload state") end;

    if (.data | type) != "array" then error("Invalid build uploads response")
    elif .links.next or .meta.paging.total > (.data | length) then error("Incomplete build uploads response")
    else . end
    | .included as $included
    # A retry can take time to appear. Ignore only failures seen before Transporter ran.
    | [.data[] | {id, state: delivery_state($included)}
       | .id as $id | select(.state != "FAILED" or ($previous | index($id) | not))]
    | map(.state) as $states
    | {
        state: (first(("VALID", "PROCESSING", "NOT_VISIBLE", "INVALID", "FAILED", "AWAITING_UPLOAD") as $state
                      | select($states | index($state)) | $state) // "NO_UPLOAD"),
        failedIDs: [.[] | select(.state == "FAILED") | .id]
      }'
}
