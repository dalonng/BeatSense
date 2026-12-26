app_name := "BeatSense"
# Tuist can clear Derived/ during generation. Keep release artifacts outside it.
release_dir := "build/TestFlight/" + datetime("%Y%m%d-%H%M%S")
archive_path := release_dir / (app_name + ".xcarchive")
export_path := release_dir / "export"

default:
    @just --list

generate:
    TUIST_ENABLE_DEVELOP=false tuist generate --no-open

open: generate
    open "{{app_name}}.xcworkspace"

# Enable AABDEVELOP and link AABDevelop in Debug and Release.
open-dev:
    TUIST_ENABLE_DEVELOP=true tuist generate --open

# Format in place and lint the full repository before the unsigned simulator build.
build: format lint generate
    #!/usr/bin/env bash
    set -euo pipefail
    xcodebuild -workspace "{{app_name}}.xcworkspace" \
        -scheme "{{app_name}}" -configuration Debug \
        -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath Derived/Build CODE_SIGNING_ALLOWED=NO build | xcbeautify

# Print the next App Store Connect build number without changing the project.
set-build:
    #!/usr/bin/env bash
    set -euo pipefail
    build_number=$(./Scripts/next-build.sh)
    echo "CURRENT_PROJECT_VERSION=$build_number"

# Archive Release and export an IPA using the account signed in to Xcode.
archive: generate
    #!/usr/bin/env bash
    set -euo pipefail
    : "${TUIST_DEVELOPMENT_TEAM:?Set TUIST_DEVELOPMENT_TEAM in .env.local and run with mise.}"
    build_number=$(./Scripts/next-build.sh)
    mkdir -p build/TestFlight
    mkdir "{{release_dir}}"
    echo "Archiving Release build $build_number to {{archive_path}}"
    xcodebuild -hideShellScriptEnvironment -workspace "{{app_name}}.xcworkspace" \
        -scheme "{{app_name}}" -configuration Release \
        -destination 'generic/platform=iOS' \
        -archivePath "{{archive_path}}" -allowProvisioningUpdates \
        CURRENT_PROJECT_VERSION="$build_number" archive | xcbeautify
    archived_build=$(plutil -extract CFBundleVersion raw -o - "{{archive_path}}/Products/Applications/{{app_name}}.app/Info.plist")
    if [[ "$archived_build" != "$build_number" ]]; then
        echo "Expected build $build_number, found $archived_build in the archive." >&2
        exit 1
    fi
    xcodebuild -exportArchive -archivePath "{{archive_path}}" \
        -exportOptionsPlist Scripts/ExportOptions.plist -exportPath "{{export_path}}" \
        -allowProvisioningUpdates | xcbeautify
    test -s "{{export_path}}/{{app_name}}.ipa" || { echo "Missing exported IPA in {{export_path}}" >&2; exit 1; }

_check-upload:
    #!/usr/bin/env bash
    set -euo pipefail
    test -d "${TRANSPORTER_APP_PATH:-/Applications/Transporter.app}" || { echo "Install Transporter or set TRANSPORTER_APP_PATH." >&2; exit 1; }
    git remote get-url --push origin >/dev/null
    changes=$(git status --porcelain --untracked-files=normal)
    if [[ -n "$changes" ]]; then
        echo "Commit or stash changes before just upload so the release tag matches the archive." >&2
        exit 1
    fi

# Upload to TestFlight and push the release tag once the build is valid.
upload: (_upload `git rev-parse --verify HEAD`)

# Capture the commit before generation and archiving, even if HEAD moves while Apple processes the build.
_upload commit: _check-upload archive
    #!/usr/bin/env bash
    set -euo pipefail
    commit={{quote(commit)}}
    head=$(git rev-parse --verify HEAD)
    changes=$(git status --porcelain --untracked-files=normal)
    if [[ "$head" != "$commit" || -n "$changes" ]]; then
        echo "Source changed during archive. Upload stopped. Check git status and rerun just upload." >&2
        exit 1
    fi
    ipa="$PWD/{{export_path}}/{{app_name}}.ipa"
    plist="{{archive_path}}/Products/Applications/{{app_name}}.app/Info.plist"
    version=$(plutil -extract CFBundleShortVersionString raw -o - "$plist")
    build=$(plutil -extract CFBundleVersion raw -o - "$plist")
    key_path=$(realpath "$ASC_PRIVATE_KEY_PATH")
    transporter=$(realpath "${TRANSPORTER_APP_PATH:-/Applications/Transporter.app}")
    next_build=$(./Scripts/next-build.sh)
    if [[ "$build" != "$next_build" ]]; then
        echo "Build $build is stale. The next build is $next_build. Rerun just upload to re-archive." >&2
        exit 1
    fi
    source ./Scripts/app-store-connect.sh
    status=$(build_upload_status "$version" "$build")
    state=$(jq -er '.state' <<< "$status")
    case "$state" in
        NO_UPLOAD|AWAITING_UPLOAD|FAILED) ;;
        *)
            echo "Upload stopped. TestFlight $version ($build) already exists ($state). Check Build Uploads." >&2
            exit 1
            ;;
    esac
    previous_failures=$(jq -ce '.failedIDs' <<< "$status")
    (
        work_dir=$(mktemp -d)
        trap 'rm -rf "$work_dir"' EXIT
        unzip -p "$ipa" "Payload/{{app_name}}.app/Info.plist" > "$work_dir/Info.plist"
        ipa_version=$(plutil -extract CFBundleShortVersionString raw -o - "$work_dir/Info.plist")
        ipa_build=$(plutil -extract CFBundleVersion raw -o - "$work_dir/Info.plist")
        if [[ "$ipa_version" != "$version" || "$ipa_build" != "$build" ]]; then
            echo "Exported IPA does not match archive $version ($build). Upload stopped." >&2
            exit 1
        fi
        mkdir "$work_dir/private_keys"
        ln -s "$key_path" "$work_dir/private_keys/AuthKey_${ASC_KEY_ID}.p8"
        cd "$work_dir"
        echo "Uploading TestFlight $version ($build) from $commit"
        xcrun iTMSTransporter -TransporterAppPath "$transporter" \
            -m upload -assetFile "$ipa" -apiKey "$ASC_KEY_ID" -apiIssuer "$ASC_ISSUER_ID"
    )
    ./Scripts/finish-upload.sh "$version" "$build" "$commit" "$previous_failures"

# Prefer a booted simulator unless a UDID is supplied.
test simulator="":
    #!/usr/bin/env bash
    set -euo pipefail
    device_id={{quote(simulator)}}
    if [[ -z "$device_id" ]]; then
        device_id=$(xcrun simctl list devices available --json | jq -r '
            [.devices | to_entries[]
             | select((.key | capture("\\.iOS-(?<major>[0-9]+)").major | tonumber) >= 27)
             | .value[]]
            | (map(select(.state == "Booted"))[0] // .[0]).udid // empty')
        if [[ -z "$device_id" ]]; then
            echo "An iOS 27 or later simulator is required to run the package tests." >&2
            exit 1
        fi
    fi
    for tests in AAA/*/Tests; do
        package_dir=${tests%/Tests}
        scheme=${package_dir##*/}
        echo "Testing $scheme on $device_id"
        (cd "$package_dir" && NSUnbufferedIO=YES xcodebuild -scheme "$scheme" \
            -destination "platform=iOS Simulator,id=$device_id" \
            -parallel-testing-enabled NO STRING_CATALOG_GENERATE_SYMBOLS=YES test 2>&1 | xcbeautify)
    done

verify: generate
    test -f "{{app_name}}.xcodeproj/project.xcproj"
    xcodebuild -list -project "{{app_name}}.xcodeproj"

# Check all Swift files with the same SwiftLint version as the Xcode build phase.
lint:
    mise --no-env exec -- swiftlint lint --config .swiftlint.yml --cache-path Derived/SwiftLint

# Format Swift files in place with the same SwiftFormat version as the Xcode build phase.
format:
    mkdir -p Derived
    mise --no-env exec -- swiftformat "{{app_name}}" AAA Project.swift Tuist.swift Tuist --exclude '**/.build,**/.swiftpm' --config .swiftformat --cache Derived/SwiftFormat.cache

audit base="main":
    ./Scripts/cognitive-audit.sh branch {{quote(base)}}

audit-wip:
    ./Scripts/cognitive-audit.sh wip
