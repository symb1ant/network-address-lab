#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs every check locally: no real network addresses in the files, each Swift package's tests, then
# the app's tests (unsigned build).
# Full output goes to build/check/.
#   Tools/check.sh
set -uo pipefail
cd "${0:A:h}/.."
logs="build/check"
mkdir -p "$logs"

run() { # name, command...
    local name="$1"; shift
    echo "==> $name"
    if "$@" > "$logs/$name.log" 2>&1; then
        grep -E "Test run with .* passed|\*\* TEST SUCCEEDED|^No unlisted" "$logs/$name.log" | tail -1 | sed 's/^/    /'
    else
        grep -E "✘|error:" "$logs/$name.log" | head -20 | sed 's/^/    /' >&2
        echo "Check failed in $name. Full output: $PWD/$logs/$name.log" >&2
        exit 1
    fi
}

run Addresses Tools/check-addresses.sh
for pkg in AddressKit; do
    run "$pkg" swift test --package-path "Packages/$pkg"
done
xcodegen generate >/dev/null
run App xcodebuild test -scheme NetworkAddressLab -destination 'platform=macOS' -derivedDataPath build/check/derived \
    CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=""
echo "==> all tests passed"
