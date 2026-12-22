#!/usr/bin/env bash
# Sourced by the TestFlight scripts and upload recipe from the repository root.
if [[ ! "${ASC_APP_ID:-}" =~ ^[0-9]+$ ]]; then
  echo "Expected a numeric ASC_APP_ID." >&2
  exit 1
fi
if [[ "${CI_XCODE_CLOUD:-}" == TRUE ]]; then
  source ./ci_scripts/build-token.sh
elif [[ ! "${ASC_KEY_ID:-}" =~ ^[A-Za-z0-9]+$ ]]; then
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
  if [[ "${CI_XCODE_CLOUD:-}" == TRUE ]]; then
    token=$(cloud_build_token) || return 1
  elif ! token=$(xcrun altool --generate-jwt --api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID" \
    --p8-file-path "$ASC_PRIVATE_KEY_PATH" 2>&1 | grep -E '^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$'); then
    echo "altool could not generate a token. Check the App Store Connect team API key." >&2
    exit 1
  fi

  printf 'Authorization: Bearer %s\n' "$token" |
    curl --disable --fail --silent --show-error --max-time 30 --retry 2 --retry-max-time 60 \
      --header @- "https://api.appstoreconnect.apple.com/v1/$1"
}

# Build Uploads can show an in-flight delivery before it appears in /builds.
# Keep an absent delivery distinct from a completed one whose build is not visible yet.
build_upload_state() {
  local version=$1 build=$2 path
  local pattern='^[0-9]+([.][0-9]+){0,2}$'
  if [[ ! "$version" =~ $pattern || ! "$build" =~ $pattern ]]; then
    echo "Expected numeric version and build strings." >&2
    return 1
  fi

  path="apps/$ASC_APP_ID/buildUploads?filter%5Bplatform%5D=IOS"
  path+="&filter%5BcfBundleShortVersionString%5D=$version&filter%5BcfBundleVersion%5D=$build"
  path+="&sort=-uploadedDate&limit=1&include=build&fields%5Bbuilds%5D=processingState,version"
  app_store_connect_get "$path" | jq -er --arg version "$version" --arg build "$build" '
    if (.data | type) != "array" then error("Invalid build uploads response")
    elif .data == [] then "NO_UPLOAD"
    else
      .data[0].attributes as $upload
      | if $upload.platform != "IOS" or $upload.cfBundleShortVersionString != $version or $upload.cfBundleVersion != $build
        then error("Unexpected build upload")
        elif $upload.state.state == "COMPLETE" then
          .data[0].relationships.build.data.id as $id
          | first(.included[]? | select(.type == "builds" and $id and .id == $id and .attributes.version == $build)
            | .attributes.processingState) // "NOT_VISIBLE"
          | if IN("VALID", "INVALID", "PROCESSING", "NOT_VISIBLE") then . else error("Unknown build state") end
        elif $upload.state.state == "FAILED" then "FAILED"
        elif $upload.state.state == "AWAITING_UPLOAD" or $upload.state.state == "PROCESSING" then $upload.state.state
        else error("Unknown build upload state") end
    end'
}
