#!/usr/bin/env bash
set -euo pipefail

# Run from the OpenWrt source root after feeds install. Use a separate Go
# toolchain so this package does not upgrade the pinned firmware's Go feed.
version=1.104.5
source_sha256=0704fa4ce8624463ce421f45f0d20ae8d710b9ee7354eaa1f4a772e9a3cd4ded
repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

test -f feeds/packages/net/tailscale/files/tailscale.init
test -f feeds/packages/net/tailscale/files/tailscale.conf
curl --fail --location --retry 3 \
  "https://codeload.github.com/tailscale/tailscale/tar.gz/refs/tags/v${version}" \
  -o "$work_dir/source.tar.gz"
echo "$source_sha256  $work_dir/source.tar.gz" | sha256sum --check
tar -xzf "$work_dir/source.tar.gz" -C "$work_dir"

(
  cd "$work_dir/tailscale-$version"
  # A static ARM64 binary works with musl; no dependency on a host glibc.
  # Keep the existing OpenWrt CLI/daemon combination and feature selection.
  CGO_ENABLED=0 GOOS=linux GOARCH=arm64 GOTOOLCHAIN=local \
    go build -mod=readonly -buildvcs=false -trimpath \
    -tags 'ts_include_cli,ts_omit_aws,ts_omit_bird,ts_omit_tap,ts_omit_kube,ts_omit_completion' \
    -ldflags "-s -w -X tailscale.com/version.shortStamp=$version -X tailscale.com/version.longStamp=$version" \
    -o "$work_dir/tailscaled" ./cmd/tailscaled
)

# Smoke-test both entry points before spending time compiling the firmware.
qemu-aarch64 "$work_dir/tailscaled" --version | tee "$work_dir/version.txt"
grep -qx "$version" "$work_dir/version.txt"
TS_BE_CLI=1 qemu-aarch64 "$work_dir/tailscaled" version | tee "$work_dir/cli-version.txt"
grep -qx "$version" "$work_dir/cli-version.txt"

# Replace the feed link, leaving the other packages and Go compiler untouched.
rm -f package/feeds/packages/tailscale
test ! -e package/tailscale-current
mkdir -p package/tailscale-current/files
cp "$repo_dir/packages/tailscale/Makefile" package/tailscale-current/Makefile
cp feeds/packages/net/tailscale/files/tailscale.init package/tailscale-current/files/
cp feeds/packages/net/tailscale/files/tailscale.conf package/tailscale-current/files/
install -m 0755 "$work_dir/tailscaled" package/tailscale-current/files/tailscaled
printf '/etc/tailscale/\n' > package/tailscale-current/files/tailscale.keep

# Do not UPX-compress: SquashFS compresses the binary in the read-only image,
# and the executable never needs a second copy in the writable overlay.
mkdir -p files/etc
cat > files/etc/tailscale-build-info <<EOF
version=$version
source=https://github.com/tailscale/tailscale/releases/tag/v$version
source_sha256=$source_sha256
go=$(go version)
binary_sha256=$(sha256sum "$work_dir/tailscaled" | cut -d ' ' -f1)
EOF
cat files/etc/tailscale-build-info
