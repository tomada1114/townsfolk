#!/usr/bin/env bash
# Tests for scripts/install-swiftlint-linux.sh. Every case runs a copy of the script
# inside a throwaway tree with its own mise.toml, uname/curl stubs, and temp install
# directory, so the real checkout is only read and nothing is downloaded. The success
# path is not run: it needs the real release zip, whose hash the script pins; CI's lint
# job is what exercises it.
set -euo pipefail
# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
trap cleanup_temp EXIT

INSTALL_SRC="${REPO_ROOT}/scripts/install-swiftlint-linux.sh"

# Prints a tree holding the script and a mise.toml pinning swiftlint $1.
make_tree() {
    local tree
    tree=$(make_temp_dir)
    mkdir "${tree}/scripts"
    cp "${INSTALL_SRC}" "${tree}/scripts/install-swiftlint-linux.sh"
    printf '[tools]\nswiftlint = "%s"\n' "$1" >"${tree}/mise.toml"
    echo "${tree}"
}

pinned_version() {
    sed -nE 's/^SWIFTLINT_VERSION="([^"]+)"$/\1/p' "${INSTALL_SRC}"
}

stub_linux() {
    # shellcheck disable=SC2016 # expanded by the stub at run time, not here
    stub_command uname 'case "$1" in -s) echo Linux ;; -m) echo x86_64 ;; esac'
}

case_too_many_arguments() {
    local tree
    tree=$(make_tree "$(pinned_version)")
    capture "${BASH}" "${tree}/scripts/install-swiftlint-linux.sh" a b
    assert_exit 1
    assert_stderr_contains "ERR_SWIFTLINT_USAGE"
    assert_stderr_contains "Expected:"
    assert_stderr_contains "Next:"
}

case_no_directory() {
    local tree
    tree=$(make_tree "$(pinned_version)")
    capture env -u RUNNER_TEMP "${BASH}" "${tree}/scripts/install-swiftlint-linux.sh"
    assert_exit 1
    assert_stderr_contains "ERR_SWIFTLINT_USAGE: no install directory"
}

case_unsupported_platform() {
    local tree
    tree=$(make_tree "$(pinned_version)")
    # shellcheck disable=SC2016 # expanded by the stub at run time, not here
    stub_command uname 'case "$1" in -s) echo Darwin ;; -m) echo arm64 ;; esac'
    capture "${BASH}" "${tree}/scripts/install-swiftlint-linux.sh" "${tree}/bin"
    assert_exit 1
    assert_stderr_contains "ERR_SWIFTLINT_UNSUPPORTED"
    assert_stderr_contains "Darwin arm64"
}

case_version_mismatch_fails_before_download() {
    local tree
    tree=$(make_tree "9.9.9")
    stub_linux
    stub_command curl 'exit 0'
    capture "${BASH}" "${tree}/scripts/install-swiftlint-linux.sh" "${tree}/bin"
    assert_exit 1
    assert_stderr_contains "ERR_SWIFTLINT_VERSION_MISMATCH"
    assert_stderr_contains "mise.toml pins '9.9.9'"
    [ ! -e "${STUB_BIN}/curl.log" ] || _fail "curl ran before the version check"
}

case_download_failure() {
    local tree
    tree=$(make_tree "$(pinned_version)")
    stub_linux
    stub_command curl 'exit 22'
    capture "${BASH}" "${tree}/scripts/install-swiftlint-linux.sh" "${tree}/bin"
    assert_exit 1
    assert_stderr_contains "ERR_SWIFTLINT_DOWNLOAD"
    [ ! -e "${tree}/bin/swiftlint" ] || _fail "swiftlint installed after a failed download"
}

case_checksum_mismatch_installs_nothing() {
    local tree
    tree=$(make_tree "$(pinned_version)")
    stub_linux
    # curl -fsSLo FILE URL: write a file that cannot match the pinned hash.
    # shellcheck disable=SC2016 # expanded by the stub at run time, not here
    stub_command curl 'echo not-a-zip > "$2"'
    capture "${BASH}" "${tree}/scripts/install-swiftlint-linux.sh" "${tree}/bin"
    assert_exit 1
    assert_stderr_contains "ERR_SWIFTLINT_CHECKSUM"
    assert_stderr_contains "Expected: sha256 "
    [ ! -e "${tree}/bin/swiftlint" ] || _fail "swiftlint installed despite a checksum mismatch"
}

run_case "too many arguments fail ERR_SWIFTLINT_USAGE" case_too_many_arguments
run_case "no DIR and no RUNNER_TEMP fails ERR_SWIFTLINT_USAGE" case_no_directory
run_case "a non-Linux-x86_64 host fails ERR_SWIFTLINT_UNSUPPORTED" case_unsupported_platform
run_case "a mise.toml pin that differs fails ERR_SWIFTLINT_VERSION_MISMATCH before any download" case_version_mismatch_fails_before_download
run_case "a failed download fails ERR_SWIFTLINT_DOWNLOAD" case_download_failure
run_case "a checksum mismatch fails ERR_SWIFTLINT_CHECKSUM and installs nothing" case_checksum_mismatch_installs_nothing
finish
