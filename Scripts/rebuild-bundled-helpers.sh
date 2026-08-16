#!/bin/bash

set -euo pipefail

readonly CABEXTRACT_VERSION="1.11"
readonly CABEXTRACT_SHA256="b5546db1155e4c718ff3d4b278573604f30dd64c3c5bfd4657cd089b823a3ac6"
readonly FNTOGGLE_COMMIT="1da10ba6a4c8360b3b0c3983e3509fdbd406c175"
readonly FNTOGGLE_MAIN_SHA256="c840c2992f81fa68212e3440f0f5a9aba2a486bc9bdd8e39f27e45292562f000"
readonly FNTOGGLE_UTILS_H_SHA256="df3d6ac337bf5c04f42fa2524594342f5d553275a4bfa6e08b953465ba991838"
readonly FNTOGGLE_UTILS_M_SHA256="b5c9218c632af9195c58a3a68a2de37770e645f461f437580ab1f77fc9de09db"

readonly SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
readonly REPOSITORY_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
readonly OUTPUT_DIRECTORY="${1:-$REPOSITORY_ROOT/Configure}"
readonly ARCHITECTURES="${ARCHS:-arm64 x86_64}"
readonly DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-10.15.4}"
readonly WORK_DIRECTORY="$(mktemp -d "${TMPDIR:-/tmp}/sikarugir-helpers.XXXXXX")"

trap 'rm -rf "$WORK_DIRECTORY"' EXIT

verify_sha256() {
    local file="$1"
    local expected="$2"
    local actual
    actual="$(shasum -a 256 "$file" | awk '{print $1}')"

    if [[ "$actual" != "$expected" ]]; then
        echo "Checksum mismatch for $file" >&2
        echo "Expected: $expected" >&2
        echo "Actual:   $actual" >&2
        exit 1
    fi
}

download() {
    local url="$1"
    local destination="$2"
    local sha256="$3"

    curl --fail --location --silent --show-error "$url" --output "$destination"
    verify_sha256 "$destination" "$sha256"
}

case "$OUTPUT_DIRECTORY" in
    /*) ;;
    *) echo "Output directory must be an absolute path: $OUTPUT_DIRECTORY" >&2; exit 1 ;;
esac

mkdir -p "$WORK_DIRECTORY/cabextract" "$WORK_DIRECTORY/fntoggle" "$WORK_DIRECTORY/slices" "$OUTPUT_DIRECTORY"

clang="$(xcrun --find clang)"
sdk_path="$(xcrun --sdk macosx --show-sdk-path)"

cabextract_archive="$WORK_DIRECTORY/cabextract.tar.gz"
download \
    "https://www.cabextract.org.uk/cabextract-${CABEXTRACT_VERSION}.tar.gz" \
    "$cabextract_archive" \
    "$CABEXTRACT_SHA256"
tar -xzf "$cabextract_archive" -C "$WORK_DIRECTORY/cabextract" --strip-components 1

for source in main.m utils.h utils.m; do
    case "$source" in
        main.m) sha256="$FNTOGGLE_MAIN_SHA256" ;;
        utils.h) sha256="$FNTOGGLE_UTILS_H_SHA256" ;;
        utils.m) sha256="$FNTOGGLE_UTILS_M_SHA256" ;;
    esac
    download \
        "https://raw.githubusercontent.com/nelsonjchen/fntoggle/${FNTOGGLE_COMMIT}/fntoggle/${source}" \
        "$WORK_DIRECTORY/fntoggle/$source" \
        "$sha256"
done

(
    cd "$WORK_DIRECTORY/cabextract"
    CC="$clang" \
    CFLAGS="-isysroot $sdk_path" \
    ./configure \
        --disable-dependency-tracking \
        --disable-silent-rules \
        >/dev/null
)

cabextract_slices=()
fntoggle_slices=()

for architecture in $ARCHITECTURES; do
    case "$architecture" in
        arm64|x86_64) ;;
        *) echo "Unsupported architecture: $architecture" >&2; exit 1 ;;
    esac

    common_flags=(
        -arch "$architecture"
        -isysroot "$sdk_path"
        "-mmacosx-version-min=$DEPLOYMENT_TARGET"
        -Os
    )
    cabextract_slice="$WORK_DIRECTORY/slices/cabextract-$architecture"
    fntoggle_slice="$WORK_DIRECTORY/slices/fntoggle-$architecture"

    "$clang" "${common_flags[@]}" \
        -Wno-deprecated-non-prototype \
        -DHAVE_CONFIG_H \
        -I"$WORK_DIRECTORY/cabextract" \
        -I"$WORK_DIRECTORY/cabextract/mspack" \
        -DMSPACK_NO_DEFAULT_SYSTEM \
        "$WORK_DIRECTORY/cabextract/src/cabextract.c" \
        "$WORK_DIRECTORY/cabextract/md5.c" \
        "$WORK_DIRECTORY/cabextract/mspack/system.c" \
        "$WORK_DIRECTORY/cabextract/mspack/cabd.c" \
        "$WORK_DIRECTORY/cabextract/mspack/lzxd.c" \
        "$WORK_DIRECTORY/cabextract/mspack/mszipd.c" \
        "$WORK_DIRECTORY/cabextract/mspack/qtmd.c" \
        -liconv \
        -o "$cabextract_slice"

    "$clang" "${common_flags[@]}" \
        -Wno-deprecated-declarations \
        -fobjc-arc \
        "$WORK_DIRECTORY/fntoggle/main.m" \
        "$WORK_DIRECTORY/fntoggle/utils.m" \
        -framework Foundation \
        -framework IOKit \
        -framework ApplicationServices \
        -o "$fntoggle_slice"

    cabextract_slices+=("$cabextract_slice")
    fntoggle_slices+=("$fntoggle_slice")
done

lipo -create "${cabextract_slices[@]}" -output "$OUTPUT_DIRECTORY/cabextract"
lipo -create "${fntoggle_slices[@]}" -output "$OUTPUT_DIRECTORY/fntoggle"
chmod 755 "$OUTPUT_DIRECTORY/cabextract" "$OUTPUT_DIRECTORY/fntoggle"

echo "Built $OUTPUT_DIRECTORY/cabextract ($(lipo -archs "$OUTPUT_DIRECTORY/cabextract"))"
echo "Built $OUTPUT_DIRECTORY/fntoggle ($(lipo -archs "$OUTPUT_DIRECTORY/fntoggle"))"
