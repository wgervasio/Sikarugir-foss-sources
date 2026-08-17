# Sikarugir Configure

This repository contains the public **Configure** component of Sikarugir. The
builds described here make `Configure.app` and its bundled helpers native on
Apple Silicon while retaining Intel compatibility. They do not establish that
the closed-source Creator, Launcher, Wine engine, or the complete Sikarugir
product is ARM64-native.

## Build

An Xcode installation with the macOS SDK is required. The Release target uses
the standard macOS architectures with `ONLY_ACTIVE_ARCH=NO`, producing a
universal `arm64` + `x86_64` application:

```sh
DERIVED_DATA="${TMPDIR:-/tmp}/SikarugirConfigureDerivedData"
xcodebuild \
  -project Configure/Configure.xcodeproj \
  -scheme Configure \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=NO \
  clean build
```

The unsigned development build is written to
`$DERIVED_DATA/Build/Products/Release/Configure.app`. Distribution builds
should use the project's normal signing identity instead of disabling code
signing.

Single-architecture builds remain available by adding either `ARCHS=arm64` or
`ARCHS=x86_64` to the command.

## Verify

Run the focused architecture validation on an Apple Silicon Mac:

```sh
Scripts/validate-architectures.sh
```

The script builds universal, ARM64-only, and Intel-only Release variants. It
uses `file` and `lipo` to inspect every executable Mach-O in each app, checks
the architecture-neutral `CustomEXE` shell launcher, and performs safe launch
smoke tests. The launch test initializes AppKit and validates Configure's
resource bundle without opening its UI or modifying a wrapper. It asserts that
the ARM64 builds run without Rosetta and that the Intel build runs through
Rosetta, then performs a CAB extraction smoke test.

For a manual check:

```sh
APP="${TMPDIR:-/tmp}/SikarugirConfigureDerivedData/Build/Products/Release/Configure.app"
file "$APP/Contents/MacOS/Configure"
lipo -archs "$APP/Contents/MacOS/Configure"
lipo -archs "$APP/Contents/Resources/cabextract"
lipo -archs "$APP/Contents/Resources/fntoggle"
```

## Bundled helpers

`Configure/cabextract` and `Configure/fntoggle` are checked-in universal
binaries because they are required resources at runtime. They are built from:

| Helper | Source | License |
| --- | --- | --- |
| cabextract 1.11 | <https://www.cabextract.org.uk/> | GPL-3.0-or-later |
| fntoggle commit `1da10ba6` | <https://github.com/nelsonjchen/fntoggle> | GPL-2.0 |

Rebuild both helpers from pinned, checksum-verified source with only macOS and
Xcode tools:

```sh
Scripts/rebuild-bundled-helpers.sh
```

`CustomEXE.app/Contents/MacOS/CustomEXE` is a POSIX shell script and has no
Mach-O architecture. It ultimately invokes `WineskinLauncher`, whose source
and binary are outside this Configure-only repository.
