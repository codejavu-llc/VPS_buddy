#!/usr/bin/env bash

# Commands and setup side effects are mocked. Fixture globals/functions are
# consumed by the sourced/extracted definitions.
# shellcheck disable=SC2034,SC2329
set -Eeuo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$ROOT/lib/packages.sh"
failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1"; ((failures += 1)); }

refused_arch_path() (
    local PATH
    local VPB_PACKAGE_MANAGER=pacman VPB_DRY_RUN=$1
    local VPB_ASSUME_YES=1 VPB_NON_INTERACTIVE=1
    shift
    export PATH=/nonexistent
    die() { printf '%s\n' "$*"; return 1; }
    run() { printf 'UNEXPECTED package command\n'; return 99; }
    section() { printf 'UNEXPECTED work before refusal\n'; return 99; }
    vpb_privileged_prefix() { printf 'UNEXPECTED privilege setup\n'; return 99; }
    command() { printf 'UNEXPECTED command lookup\n'; return 99; }
    "$@"
)
for dry in 0 1; do
    for profile in system bug-hunter advanced; do
        status=0
        if [[ "$profile" == system ]]; then
            output=$(refused_arch_path "$dry" vpb_install_system_packages) || status=$?
        else
            output=$(refused_arch_path "$dry" vpb_install_profile_packages "$profile") || status=$?
        fi
        if [[ "$status" == 1 && "$output" == *'fully updated Arch system'* && "$output" == *'--no-system-packages'* && "$output" != *UNEXPECTED* ]]; then
            pass "Arch $profile refuses before commands (dry-run=$dry, --yes)"
        else
            fail "Arch $profile refuses before commands (dry-run=$dry, --yes)"
        fi
    done
done

unchanged_other_manager() (
    local PATH
    VPB_PACKAGE_MANAGER=$1
    VPB_DISTRO_ID=ubuntu
    VPB_DRY_RUN=0
    export PATH=/nonexistent
    calls=()
    section() { :; }
    info() { :; }
    success() { :; }
    die() { return 1; }
    vpb_privileged_prefix() { VPB_PRIVILEGED=(mock-sudo); }
    run() { calls+=("$(printf '%s ' "$@")"); }
    command() { return 1; }
    vpb_install_system_packages
    case "$VPB_PACKAGE_MANAGER" in
        apt) [[ ${#calls[@]} == 2 && "${calls[0]}" == 'mock-sudo apt-get update -qq ' && "${calls[1]}" == 'mock-sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends '* ]] ;;
        dnf) [[ ${#calls[@]} == 1 && "${calls[0]}" == 'mock-sudo dnf install -y '* ]] ;;
        apk) [[ ${#calls[@]} == 1 && "${calls[0]}" == 'mock-sudo apk add --no-cache '* ]] ;;
        zypper) [[ ${#calls[@]} == 1 && "${calls[0]}" == 'mock-sudo zypper --non-interactive install '* ]] ;;
    esac || return 1
    calls=()
    vpb_install_profile_packages advanced
    case "$VPB_PACKAGE_MANAGER" in
        apt) [[ ${#calls[@]} == 1 && "${calls[0]}" == 'mock-sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends chromium-browser ' ]] ;;
        dnf) [[ ${#calls[@]} == 1 && "${calls[0]}" == 'mock-sudo dnf install -y chromium ' ]] ;;
        apk) [[ ${#calls[@]} == 1 && "${calls[0]}" == 'mock-sudo apk add --no-cache chromium ' ]] ;;
        zypper) [[ ${#calls[@]} == 1 && "${calls[0]}" == 'mock-sudo zypper --non-interactive install chromium ' ]] ;;
    esac
)
for manager in apt dnf apk zypper; do
    if unchanged_other_manager "$manager"; then
        pass "$manager dependency/browser commands remain mocked and unchanged"
    else
        fail "$manager dependency/browser commands remain mocked and unchanged"
    fi
done

# Load only the real setup function definition; never source/execute the CLI's
# initialization or dispatch. Every action below is a no-op or refusal mock.
setup_definition=$(awk '/^vpb_setup\(\) \{/ {copy=1} copy {print} copy && /^}/ {exit}' "$ROOT/vpsbuddy")
[[ "$setup_definition" == 'vpb_setup() {'* ]] || { printf 'Setup test boundary missing.\n' >&2; exit 1; }
eval "$setup_definition"

skip_arch_packages() (
    local PATH
    local VPB_ASSUME_YES=0 VPB_NON_INTERACTIVE=0
    export PATH=/nonexistent
    VPB_PACKAGE_MANAGER=pacman
    VPB_RECOMMENDED_PROFILE=advanced
    VPB_HARDWARE_CLASS=large
    VPB_DISK_FREE_GB=100
    VPB_TOOLS_DIR=/synthetic/tools
    VPB_WORDLISTS_DIR=/synthetic/wordlists
    VPB_BIN_DIR=/synthetic/bin
    VPB_BOLD=''
    VPB_RESET=''
    VPB_INSTALL_FAILURES=0
    runtime_calls=0
    tool_calls=0
    for helper in show_banner section warn info success vpb_detect_platform vpb_detect_hardware \
        vpb_require_supported_platform vpb_profile_valid vpb_prepare_dirs vpb_init_log \
        vpb_configure_shell_path vpb_save_config; do
        eval "$helper() { :; }"
    done
    vpb_normalize_path() { printf '%s' "$1"; }
    vpb_profile_tool_count() { printf '0'; }
    vpb_profile_size_mb() { printf '0'; }
    vpb_profile_label() { printf 'Advanced'; }
    vpb_platform_summary() { printf 'mock Arch'; }
    confirm() { [[ "$VPB_ASSUME_YES" == 1 && "$VPB_NON_INTERACTIVE" == 1 ]]; }
    vpb_install_system_packages() { printf 'UNEXPECTED dependency path\n'; return 99; }
    vpb_install_profile_packages() { printf 'UNEXPECTED browser path\n'; return 99; }
    vpb_install_go() { ((runtime_calls += 1)); }
    vpb_install_profile_tools() { ((tool_calls += 1)); }
    vpb_sync_content() { printf 'UNEXPECTED content path\n'; return 99; }
    run() { printf 'UNEXPECTED external command\n'; return 99; }
    vpb_setup --profile advanced --no-system-packages --no-wordlists --yes --non-interactive
    [[ "$runtime_calls" == 1 && "$tool_calls" == 1 ]]
)
status=0
output=$(skip_arch_packages) || status=$?
if [[ "$status" == 0 && "$output" != *UNEXPECTED* ]]; then
    pass 'Arch --no-system-packages skips dependency/browser paths with mocked later actions'
else
    fail 'Arch --no-system-packages skips dependency/browser paths with mocked later actions'
fi

if ((failures)); then
    printf '%s package test(s) failed\n' "$failures" >&2
    exit 1
fi
printf 'All mocked package tests passed.\n'
