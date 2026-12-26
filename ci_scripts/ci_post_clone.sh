#!/usr/bin/env bash
set -euo pipefail

cd -- "${CI_PRIMARY_REPOSITORY_PATH:?Missing Xcode Cloud checkout path}"

# Resolve the app build number before running any package manager or project code.
# Xcode Cloud's own run number remains independent of the TestFlight uploads.
if [[ "${CI_XCODE_CLOUD:-}" != TRUE ]]; then
  echo "Expected the Xcode Cloud environment." >&2
  exit 1
fi
build_number=$(./Scripts/next-build.sh)
unset ASC_BUILD_TOKEN_SECRET
export TUIST_BUILD_NUMBER="$build_number"
echo "Generating BeatSense with CURRENT_PROJECT_VERSION=$build_number"

# The app's build phase also runs mise, in a separate shell.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin"
if ! command -v mise >/dev/null 2>&1; then
  HOMEBREW_NO_AUTO_UPDATE=1 brew install mise
fi

mise trust ./mise.toml
./Scripts/setup.sh

# Tuist symlinks the workspace lockfile to .package.resolved. Compare with Git
# so dependency resolution during generation cannot silently change the pins.
git show HEAD:.package.resolved | cmp - BeatSense.xcworkspace/xcshareddata/swiftpm/Package.resolved

mise exec -- just lint
