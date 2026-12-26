#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

version=${1:?Expected CFBundleShortVersionString}
build=${2:?Expected CFBundleVersion}
revision=${3:?Expected the archived Git commit}
commit=$(git rev-parse --verify --end-of-options "$revision^{commit}")

./Scripts/wait-for-build.sh "$version" "$build" "${4:-[]}"

tag="v$version-$build"
ref="refs/tags/$tag"
if git show-ref --verify --quiet "$ref"; then
  tagged_commit=$(git rev-parse --verify "$ref^{commit}")
  if [[ "$tagged_commit" != "$commit" ]]; then
    echo "TestFlight is valid, but $tag already points to $tagged_commit instead of $commit. Tag unchanged." >&2
    exit 1
  fi
else
  git tag -a "$tag" "$commit" -m "BeatSense TestFlight $version ($build)"
fi

# Explicitly opt out of push.followTags so other annotated tags stay local.
if ! git push --no-follow-tags origin "$ref:$ref"; then
  echo "TestFlight is valid. Check origin and retry only the tag push, without uploading again:" >&2
  echo "git push --no-follow-tags origin $ref:$ref" >&2
  exit 1
fi
