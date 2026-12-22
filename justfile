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

# Format sources in place before the unsigned simulator build.
build: format generate
    xcodebuild -workspace "{{app_name}}.xcworkspace" \
        -scheme "{{app_name}}" -configuration Debug \
        -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath Derived/Build CODE_SIGNING_ALLOWED=NO build

# Print the next App Store Connect build number without changing the project.
set-build:
    #!/usr/bin/env bash
    set -euo pipefail
    build_number=$(./Scripts/next-build.sh)
    echo "CURRENT_PROJECT_VERSION=$build_number"

# Archive Release with the next build number and export a signed IPA.
archive: generate
    #!/usr/bin/env bash
    set -euo pipefail
    : "${TUIST_DEVELOPMENT_TEAM:?Set TUIST_DEVELOPMENT_TEAM in .env.local and run with mise.}"
    build_number=$(./Scripts/next-build.sh)
    key_path=$(realpath "$ASC_PRIVATE_KEY_PATH")
    auth_args=(
        -authenticationKeyPath "$key_path"
        -authenticationKeyID "$ASC_KEY_ID"
        -authenticationKeyIssuerID "$ASC_ISSUER_ID"
    )
    mkdir -p build/TestFlight
    mkdir "{{release_dir}}"
    echo "Archiving Release build $build_number to {{archive_path}}"
    xcodebuild -quiet -workspace "{{app_name}}.xcworkspace" \
        -scheme "{{app_name}}" -configuration Release \
        -destination 'generic/platform=iOS' \
        -archivePath "{{archive_path}}" -allowProvisioningUpdates "${auth_args[@]}" \
        CURRENT_PROJECT_VERSION="$build_number" archive
    archived_build=$(plutil -extract CFBundleVersion raw -o - "{{archive_path}}/Products/Applications/{{app_name}}.app/Info.plist")
    if [[ "$archived_build" != "$build_number" ]]; then
        echo "Expected build $build_number, found $archived_build in the archive." >&2
        exit 1
    fi
    xcodebuild -quiet -exportArchive -archivePath "{{archive_path}}" \
        -exportOptionsPlist Scripts/ExportOptions.plist -exportPath "{{export_path}}" \
        -allowProvisioningUpdates "${auth_args[@]}"
    test -s "{{export_path}}/{{app_name}}.ipa" || { echo "Missing exported IPA in {{export_path}}" >&2; exit 1; }

_check-transporter:
    @test -d "${TRANSPORTER_APP_PATH:-/Applications/Transporter.app}" || { echo "Install Transporter or set TRANSPORTER_APP_PATH." >&2; exit 1; }

# Archive, export and upload the IPA to TestFlight with Transporter.
upload: _check-transporter archive
    #!/usr/bin/env bash
    set -euo pipefail
    ipa="$PWD/{{export_path}}/{{app_name}}.ipa"
    key_path=$(realpath "$ASC_PRIVATE_KEY_PATH")
    transporter=$(realpath "${TRANSPORTER_APP_PATH:-/Applications/Transporter.app}")
    work_dir=$(mktemp -d)
    trap 'rm -rf "$work_dir"' EXIT
    mkdir "$work_dir/private_keys"
    ln -s "$key_path" "$work_dir/private_keys/AuthKey_${ASC_KEY_ID}.p8"
    cd "$work_dir"
    xcrun iTMSTransporter -TransporterAppPath "$transporter" \
        -m upload -assetFile "$ipa" -apiKey "$ASC_KEY_ID" -apiIssuer "$ASC_ISSUER_ID"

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
        (cd "$package_dir" && xcodebuild -scheme "$scheme" \
            -destination "platform=iOS Simulator,id=$device_id" \
            -parallel-testing-enabled NO STRING_CATALOG_GENERATE_SYMBOLS=YES test)
    done

verify: generate
    test -f "{{app_name}}.xcodeproj/project.xcproj"
    xcodebuild -list -project "{{app_name}}.xcodeproj"

lint:
    swiftlint lint --config .swiftlint.yml --cache-path Derived/SwiftLint

format:
    mkdir -p Derived
    swiftformat "{{app_name}}" AAA Project.swift Tuist.swift Tuist --exclude '**/.build,**/.swiftpm' --config .swiftformat --cache Derived/SwiftFormat.cache

audit base="main":
    ./Scripts/cognitive-audit.sh branch {{quote(base)}}

audit-wip:
    ./Scripts/cognitive-audit.sh wip
