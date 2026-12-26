#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source ./Scripts/app-store-connect.sh

version=${1:?Expected CFBundleShortVersionString}
build=${2:?Expected CFBundleVersion}
previous_failures=${3:-[]}

started_at=$SECONDS
deadline=$((started_at + 1800))
for ((attempt = 1; SECONDS < deadline; attempt++)); do
  state=$(build_upload_status "$version" "$build" "$previous_failures" | jq -er '.state')

  elapsed=$((SECONDS - started_at))
  printf '[%s] TestFlight %s (%s): %s  [#%d | elapsed %02d:%02d]\n' \
    "$(date '+%H:%M:%S')" "$version" "$build" "$state" "$attempt" "$((elapsed / 60))" "$((elapsed % 60))"
  case "$state" in
    VALID) exit 0 ;;
    FAILED|INVALID)
      echo "Processing failed. Check TestFlight > Build Uploads for details." >&2
      exit 1 ;;
    NO_UPLOAD|NOT_VISIBLE|AWAITING_UPLOAD|PROCESSING) ;;
    *) echo "Unexpected App Store Connect processing state." >&2; exit 1 ;;
  esac
  remaining=$((deadline - SECONDS))
  (( remaining > 0 )) || break
  sleep "$((remaining < 30 ? remaining : 30))"
done

echo "Timed out waiting for TestFlight $version ($build). Check Build Uploads before retrying." >&2
exit 1
