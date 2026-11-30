#!/bin/sh

set -eu

repository_path="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/.." && pwd)}"
local_config="$repository_path/Configs/Local.xcconfig"

if [ ! -f "$local_config" ]; then
    cp "$repository_path/Configs/Local.xcconfig.example" "$local_config"
fi

download_directory="$(mktemp -d)"
trap 'rm -rf "$download_directory"' EXIT

install_framework() {
    framework_name="$1"
    archive_url="$2"
    checksum="$3"
    framework_path="$repository_path/Frameworks/$framework_name.xcframework"

    if [ -d "$framework_path" ]; then
        return
    fi

    archive="$download_directory/$framework_name.tar.xz"
    curl --fail --location --retry 3 --output "$archive" "$archive_url"
    printf '%s  %s\n' "$checksum" "$archive" | shasum -a 256 --check
    tar -xJf "$archive" -C "$download_directory"
    mkdir -p "$(dirname "$framework_path")"
    mv "$download_directory/$framework_name-binary/$framework_name.xcframework" "$framework_path"
}

install_framework \
    MobileVLCKit \
    "https://download.videolan.org/cocoapods/prod/MobileVLCKit-3.3.17-21ce5c0e-cb1e02fb.tar.xz" \
    "fb2d38633fec6eb2ecbad56dc99ed765f3b416708fe48c50ca6a79f7a7012ac1"

install_framework \
    TVVLCKit \
    "https://download.videolan.org/cocoapods/prod/TVVLCKit-3.7.3-319ed2c0-79128878.tar.xz" \
    "b5f90c226ed54d9dc1c03901c60dc7749b74a53caace2c3047e4c0b7a063e46c"
