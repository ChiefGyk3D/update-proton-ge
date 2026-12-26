#!/bin/bash
set -euo pipefail

# Cleanup on exit
cleanup() {
    rm -rf /tmp/proton-ge-custom
}
trap cleanup EXIT

# Determine Steam compatibility directory
if [[ -d ~/.var/app/com.valvesoftware.Steam/data/Steam ]]; then
    COMPAT_DIR=~/.var/app/com.valvesoftware.Steam/data/Steam/compatibilitytools.d
elif [[ -d ~/.steam/root ]]; then
    COMPAT_DIR=~/.steam/root/compatibilitytools.d
elif [[ -d ~/.steam/steam ]]; then
    COMPAT_DIR=~/.steam/steam/compatibilitytools.d
else
    echo "Error: Could not find Steam installation"
    exit 1
fi

echo "Creating temporary working directory..."
rm -rf /tmp/proton-ge-custom
mkdir -p /tmp/proton-ge-custom
cd /tmp/proton-ge-custom

# Fetch release info once
echo "Fetching latest release info..."
release_info=$(curl -s https://api.github.com/repos/GloriousEggroll/proton-ge-custom/releases/latest)

# Match release assets for host architecture (GE-Proton 11+ ships x86_64 and aarch64)
ARCH="$(uname -m)"
[[ "$ARCH" == "arm64" ]] && ARCH="aarch64"

# Parse URLs (using jq if available, fallback to grep)
if command -v jq &>/dev/null; then
    version=$(echo "$release_info" | jq -r '.tag_name')
    tarball_url=$(echo "$release_info" | jq -r --arg arch "$ARCH" '
        ([.assets[] | select(.name | endswith("-" + $arch + ".tar.gz")) | .browser_download_url]) as $arch_matches
        | ([.assets[] | select(.name | endswith(".tar.gz")) | .browser_download_url]) as $all_matches
        | if ($arch_matches | length) == 1 then $arch_matches[0]
          elif ($arch_matches | length) == 0 and ($all_matches | length) == 1 then $all_matches[0]
          else empty end
    ')
    checksum_url=$(echo "$release_info" | jq -r --arg arch "$ARCH" '
        ([.assets[] | select(.name | endswith("-" + $arch + ".sha512sum")) | .browser_download_url]) as $arch_matches
        | ([.assets[] | select(.name | endswith(".sha512sum")) | .browser_download_url]) as $all_matches
        | if ($arch_matches | length) == 1 then $arch_matches[0]
          elif ($arch_matches | length) == 0 and ($all_matches | length) == 1 then $all_matches[0]
          else empty end
    ')
else
    version=$(echo "$release_info" | grep '"tag_name"' | head -n1 | cut -d\" -f4)
    tarball_url=$(echo "$release_info" | grep browser_download_url | cut -d\" -f4 | grep -E -- "-${ARCH}\.tar\.gz$" | head -n1 || true)
    if [[ -z "$tarball_url" ]]; then
        all_tarballs=$(echo "$release_info" | grep browser_download_url | cut -d\" -f4 | grep '\.tar\.gz$' || true)
        if [[ -n "$all_tarballs" ]] && [[ $(printf '%s\n' "$all_tarballs" | wc -l) -eq 1 ]]; then
            tarball_url="$all_tarballs"
        fi
    fi
    checksum_url=$(echo "$release_info" | grep browser_download_url | cut -d\" -f4 | grep -E -- "-${ARCH}\.sha512sum$" | head -n1 || true)
    if [[ -z "$checksum_url" ]]; then
        all_checksums=$(echo "$release_info" | grep browser_download_url | cut -d\" -f4 | grep '\.sha512sum$' || true)
        if [[ -n "$all_checksums" ]] && [[ $(printf '%s\n' "$all_checksums" | wc -l) -eq 1 ]]; then
            checksum_url="$all_checksums"
        fi
    fi
fi

if [[ -z "$tarball_url" || -z "$checksum_url" ]]; then
    echo "Error: Could not find release assets for ${version:-latest} (${ARCH})" >&2
    exit 1
fi

tarball_name=$(basename "$tarball_url")

# Check if already installed
if [[ -d "$COMPAT_DIR/$version" || -d "$COMPAT_DIR/${tarball_name%.tar.gz}" ]]; then
    echo "Already up to date: $version"
    exit 0
fi

echo "Downloading $version..."
curl -# -L "$tarball_url" -o "$tarball_name"
curl -# -L "$checksum_url" -o "$(basename "$checksum_url")"

echo "Verifying checksum..."
sha512sum -c "$(basename "$checksum_url")"

mkdir -p "$COMPAT_DIR"
echo "Extracting to $COMPAT_DIR..."
tar -xf "$tarball_name" -C "$COMPAT_DIR/"

echo "✅ Successfully installed $version"
echo "Restart Steam to use the new Proton version."
