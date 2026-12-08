app_name := "BeatSense"

default:
    @just --list

# Generate the Xcode workspace.
generate:
    tuist generate --no-open

# Generate and open the workspace in Xcode.
open: generate
    open "{{app_name}}.xcworkspace"

# Generate and open the workspace in Xcode Beta.
open-beta: generate
    open -a "/Applications/Xcode-beta.app" "{{app_name}}.xcworkspace"

# Format and build for iOS Simulator without signing.
build: format generate
    xcodebuild -workspace "{{app_name}}.xcworkspace" \
        -scheme "{{app_name}}" -configuration Debug \
        -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath Derived/Build CODE_SIGNING_ALLOWED=NO build

# Run all package tests on an existing iOS simulator (optionally specify its UDID).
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

# Check that Xcode can read the generated JSON project.
verify: generate
    test -f "{{app_name}}.xcodeproj/project.xcproj"
    xcodebuild -list -project "{{app_name}}.xcodeproj"

# Lint app, local packages, and Tuist configuration.
lint:
    swiftlint lint --config .swiftlint.yml --cache-path Derived/SwiftLint

# Format app, local packages, and Tuist configuration in place.
format:
    mkdir -p Derived
    swiftformat "{{app_name}}" AAA Project.swift Tuist.swift Tuist \
        --exclude '**/.build,**/.swiftpm' \
        --config .swiftformat --cache Derived/SwiftFormat.cache

# Audit committed changes against an origin branch (defaults to main).
audit base="main":
    ./Scripts/cognitive-audit.sh branch {{quote(base)}}

# Audit staged and unstaged changes.
audit-wip:
    ./Scripts/cognitive-audit.sh wip
