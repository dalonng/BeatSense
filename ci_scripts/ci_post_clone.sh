#!/usr/bin/env bash
set -euo pipefail

cd -- "${CI_PRIMARY_REPOSITORY_PATH:?Missing Xcode Cloud checkout path}"
export TUIST_DEVELOPMENT_TEAM="${CI_TEAM_ID:?Missing Xcode Cloud team ID}"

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
