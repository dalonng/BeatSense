#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source ./Scripts/app-store-connect.sh

version=${1:?Expected CFBundleShortVersionString}
build=${2:?Expected CFBundleVersion}
for value in "$version" "$build"; do
  if [[ ! "$value" =~ ^[0-9]+([.][0-9]+){0,2}$ ]]; then
    echo "Expected numeric version and build strings." >&2
    exit 1
  fi
done

# Failed uploads can reuse a build number. Check the newest matching delivery,
# including failures that never produce a visible TestFlight build.
path="apps/$ASC_APP_ID/buildUploads?filter%5Bplatform%5D=IOS"
path+="&filter%5BcfBundleShortVersionString%5D=$version&filter%5BcfBundleVersion%5D=$build"
path+="&sort=-uploadedDate&limit=1&include=build&fields%5Bbuilds%5D=processingState,version"

deadline=$((SECONDS + 1800))
while (( SECONDS < deadline )); do
  state=$(app_store_connect_get "$path" | jq -er --arg version "$version" --arg build "$build" '
    if (.data | type) != "array" then error("Invalid build uploads response")
    elif .data == [] then "NOT_VISIBLE"
    else
      .data[0].attributes as $upload
      | if $upload.platform != "IOS" or $upload.cfBundleShortVersionString != $version or $upload.cfBundleVersion != $build
        then error("Unexpected build upload")
        elif $upload.state.state == "COMPLETE" then
          .data[0].relationships.build.data.id as $id
          | first(.included[]? | select(.type == "builds" and $id and .id == $id and .attributes.version == $build)
            | .attributes.processingState) // "NOT_VISIBLE"
        elif $upload.state.state == "FAILED" then "FAILED"
        elif $upload.state.state == "AWAITING_UPLOAD" or $upload.state.state == "PROCESSING" then $upload.state.state
        else error("Unknown build upload state") end
    end')

  echo "TestFlight $version ($build): $state"
  case "$state" in
    VALID) exit 0 ;;
    FAILED|INVALID)
      echo "Processing failed. Check TestFlight > Build Uploads for details." >&2
      exit 1 ;;
    NOT_VISIBLE|AWAITING_UPLOAD|PROCESSING) ;;
    *) echo "Unexpected App Store Connect processing state." >&2; exit 1 ;;
  esac
  remaining=$((deadline - SECONDS))
  (( remaining > 0 )) || break
  sleep "$((remaining < 30 ? remaining : 30))"
done

echo "Timed out waiting for TestFlight $version ($build). Check Build Uploads before retrying." >&2
exit 1
