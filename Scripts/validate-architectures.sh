#!/bin/bash

set -euo pipefail

readonly SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
readonly REPOSITORY_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
readonly PROJECT="$REPOSITORY_ROOT/Configure/Configure.xcodeproj"
readonly WORK_DIRECTORY="$(mktemp -d "${TMPDIR:-/tmp}/sikarugir-architecture-validation.XXXXXX")"

trap 'rm -rf "$WORK_DIRECTORY"' EXIT

assert_architectures() {
    local binary="$1"
    shift
    local actual
    local architecture
    local actual_count=0

    actual="$(lipo -archs "$binary")"
    for architecture in $actual; do
        actual_count=$((actual_count + 1))
    done

    if [[ "$actual_count" -ne "$#" ]]; then
        echo "Unexpected architectures for $binary: $actual" >&2
        exit 1
    fi

    for architecture in "$@"; do
        if [[ " $actual " != *" $architecture "* ]]; then
            echo "Missing $architecture in $binary: $actual" >&2
            exit 1
        fi
    done
}

assert_contains_architectures() {
    local binary="$1"
    shift
    local actual
    local architecture

    actual="$(lipo -archs "$binary")"
    for architecture in "$@"; do
        if [[ " $actual " != *" $architecture "* ]]; then
            echo "Missing $architecture in $binary: $actual" >&2
            exit 1
        fi
    done
}

build_variant() {
    local name="$1"
    shift
    local derived_data="$WORK_DIRECTORY/$name"
    local log="$WORK_DIRECTORY/$name.log"

    echo "Building $name Configure.app" >&2
    if ! xcodebuild \
        -project "$PROJECT" \
        -scheme Configure \
        -configuration Release \
        -destination "generic/platform=macOS" \
        -derivedDataPath "$derived_data" \
        CODE_SIGNING_ALLOWED=NO \
        "$@" \
        clean build \
        >"$log" 2>&1; then
        tail -100 "$log" >&2
        exit 1
    fi

    echo "$derived_data/Build/Products/Release/Configure.app"
}

validate_bundle() {
    local app="$1"
    shift
    local required_architectures=("$@")
    local executable="$app/Contents/MacOS/Configure"
    local resources="$app/Contents/Resources"
    local file

    assert_architectures "$executable" "${required_architectures[@]}"
    assert_architectures "$resources/cabextract" arm64 x86_64
    assert_architectures "$resources/fntoggle" arm64 x86_64

    test -x "$resources/CustomEXE.app/Contents/MacOS/CustomEXE"
    /bin/sh -n "$resources/CustomEXE.app/Contents/MacOS/CustomEXE"

    while IFS= read -r -d '' file; do
        if file -b "$file" | grep -q "Mach-O"; then
            assert_contains_architectures "$file" "${required_architectures[@]}"
            file "$file"
        fi
    done < <(find "$app" -type f -perm -111 -print0)
}

smoke_test_application() {
    local app="$1"
    local architecture="$2"
    local translated="$3"
    local expected="architecture=$architecture translated=$translated"
    local actual

    actual="$(arch "-$architecture" "$app/Contents/MacOS/Configure" --architecture-smoke-test)"
    if [[ "$actual" != "$expected" ]]; then
        echo "Configure launch smoke test failed." >&2
        echo "Expected: $expected" >&2
        echo "Actual:   $actual" >&2
        exit 1
    fi

    echo "Configure launch smoke passed: $actual"
}

assert_architectures "$REPOSITORY_ROOT/Configure/cabextract" arm64 x86_64
assert_architectures "$REPOSITORY_ROOT/Configure/fntoggle" arm64 x86_64

universal_app="$(build_variant universal)"
arm64_app="$(build_variant arm64 ARCHS=arm64 ONLY_ACTIVE_ARCH=NO)"
x86_64_app="$(build_variant x86_64 ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO)"

validate_bundle "$universal_app" arm64 x86_64
validate_bundle "$arm64_app" arm64
validate_bundle "$x86_64_app" x86_64
smoke_test_application "$universal_app" arm64 no
smoke_test_application "$arm64_app" arm64 no
smoke_test_application "$x86_64_app" x86_64 yes

sample_cab="$WORK_DIRECTORY/sample.cab"
printf '4d5343460000000046000000000000002c000000000000000301010001000000d20400003e00000001000000000000000000000000003246899d200061000000000000000000' |
    xxd -r -p >"$sample_cab"
mkdir "$WORK_DIRECTORY/extracted"
"$universal_app/Contents/Resources/cabextract" \
    -q \
    -d "$WORK_DIRECTORY/extracted" \
    "$sample_cab"
test -f "$WORK_DIRECTORY/extracted/a"

native_architecture="$(uname -m)"
set +e
arch "-$native_architecture" \
    "$universal_app/Contents/Resources/fntoggle" \
    invalid \
    >/dev/null 2>&1
fntoggle_status=$?
set -e
if [[ "$fntoggle_status" -ne 255 ]]; then
    echo "fntoggle failed its non-mutating launch check: exit $fntoggle_status" >&2
    exit 1
fi

echo "Architecture validation passed."
