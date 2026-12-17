app_name := "BeatSense"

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
