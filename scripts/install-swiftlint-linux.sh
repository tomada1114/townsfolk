#!/usr/bin/env bash
# Installs SwiftLint on Linux x86_64 from its release's fully static build, for CI's
# `lint` job (`just install-swiftlint-linux`):
#
#   scripts/install-swiftlint-linux.sh [DIR]    install DIR/swiftlint (default: $RUNNER_TEMP/swiftlint-bin)
#
# Why not mise: mise installs the release's `swiftlint` binary, which is dynamically
# linked against the host's libxml2.so.2 and libcurl.so.4. ubuntu-latest moving to 26.04
# dropped libxml2.so.2 and failed the job. The same release zip ships `swiftlint-static`,
# which needs no shared library, so a runner-image change cannot break it. It is the
# same SwiftLint at the same version and reads the same .swiftlint.yml.
#
# The version is mise.toml's swiftlint pin; the zip is checked against
# SWIFTLINT_LINUX_AMD64_SHA256 below before it is unpacked. Renovate bumps only
# mise.toml, so a SwiftLint bump fails this script (ERR_SWIFTLINT_VERSION_MISMATCH)
# until SWIFTLINT_VERSION and SWIFTLINT_LINUX_AMD64_SHA256 are updated together: take
# the hash from `gh release view <version> -R realm/SwiftLint --json assets` (the
# swiftlint_linux_amd64.zip digest) and never loosen the check.
#
# When GITHUB_PATH is set (GitHub Actions) DIR is appended to it, so later steps find
# `swiftlint` on PATH. Needs curl, unzip and shasum; no git work tree.
#
# Errors (each followed by Expected:/Actual:/Next: lines, exit 1):
#   ERR_SWIFTLINT_USAGE             too many arguments, or no DIR and no $RUNNER_TEMP
#   ERR_SWIFTLINT_UNSUPPORTED       not Linux x86_64
#   ERR_SWIFTLINT_VERSION_MISMATCH  mise.toml's pin differs from SWIFTLINT_VERSION
#   ERR_SWIFTLINT_DOWNLOAD          the release zip could not be downloaded or unpacked
#   ERR_SWIFTLINT_CHECKSUM          the downloaded zip does not match the pinned hash
set -euo pipefail

SWIFTLINT_VERSION="0.65.1"
SWIFTLINT_LINUX_AMD64_SHA256="caeed6f4a679c35539ffaf124f6c4ab4a8416917f7d8796279dc52b74026059d"

fail() { # fail <CODE> <what failed> <expected> <actual> <next>
    echo "ERR_SWIFTLINT_$1: $2" >&2
    echo "Expected: $3" >&2
    echo "Actual: $4" >&2
    echo "Next: $5" >&2
    exit 1
}

[ $# -le 1 ] || fail USAGE "unexpected arguments: $*" "at most one argument, the install directory" "$# arguments" "usage: scripts/install-swiftlint-linux.sh [DIR]"
DEST="${1:-}"
if [ -z "${DEST}" ] && [ -n "${RUNNER_TEMP:-}" ]; then
    DEST="${RUNNER_TEMP}/swiftlint-bin"
fi
[ -n "${DEST}" ] || fail USAGE "no install directory" "a DIR argument, or RUNNER_TEMP set" "neither is set" "usage: scripts/install-swiftlint-linux.sh DIR"

if [ "$(uname -s)" != "Linux" ] || [ "$(uname -m)" != "x86_64" ]; then
    fail UNSUPPORTED "this installer is for Linux x86_64" "uname -s Linux and uname -m x86_64" "$(uname -s) $(uname -m)" "on macOS use \`mise install swiftlint\` (just install)"
fi

cd "$(dirname "$0")/.."

PINNED=$(sed -nE 's/^swiftlint = "([^"]+)"$/\1/p' mise.toml)
if [ "${PINNED}" != "${SWIFTLINT_VERSION}" ]; then
    fail VERSION_MISMATCH "mise.toml's swiftlint pin and this script's SWIFTLINT_VERSION differ" "both ${SWIFTLINT_VERSION}" "mise.toml pins '${PINNED}'" "set SWIFTLINT_VERSION and SWIFTLINT_LINUX_AMD64_SHA256 in scripts/install-swiftlint-linux.sh for ${PINNED:-the new version}"
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/swiftlint-install.XXXXXX")
trap 'rm -rf "${WORK}"' EXIT
ARCHIVE="swiftlint_linux_amd64.zip"
URL="https://github.com/realm/SwiftLint/releases/download/${SWIFTLINT_VERSION}/${ARCHIVE}"

curl -fsSLo "${WORK}/${ARCHIVE}" "${URL}" ||
    fail DOWNLOAD "could not download ${ARCHIVE}" "a downloadable release asset" "curl failed for ${URL}" "check that release ${SWIFTLINT_VERSION} exists and has ${ARCHIVE}, then re-run"

ACTUAL=$(shasum -a 256 "${WORK}/${ARCHIVE}" | awk '{print $1}')
if [ "${ACTUAL}" != "${SWIFTLINT_LINUX_AMD64_SHA256}" ]; then
    fail CHECKSUM "${ARCHIVE} does not match the pinned hash" "sha256 ${SWIFTLINT_LINUX_AMD64_SHA256}" "sha256 ${ACTUAL}" "if ${SWIFTLINT_VERSION} was just bumped, update SWIFTLINT_LINUX_AMD64_SHA256 from the release's asset digest; otherwise treat the asset as tampered with"
fi

mkdir -p "${DEST}"
unzip -q -j -o "${WORK}/${ARCHIVE}" swiftlint-static -d "${WORK}" ||
    fail DOWNLOAD "could not unpack swiftlint-static from ${ARCHIVE}" "swiftlint-static inside the zip" "unzip failed" "check the release's asset layout"
mv "${WORK}/swiftlint-static" "${DEST}/swiftlint"
chmod +x "${DEST}/swiftlint"

if [ -n "${GITHUB_PATH:-}" ]; then
    echo "${DEST}" >>"${GITHUB_PATH}"
fi
"${DEST}/swiftlint" version
