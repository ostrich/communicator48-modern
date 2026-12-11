# shellcheck shell=bash
# Shared by the setup and launch scripts.

status() {
    printf '==> %s\n' "$*" >&2
}

warn() {
    printf 'Warning: %s\n' "$*" >&2
}

error() {
    printf 'Error: %s\n' "$*" >&2
}

die() {
    error "$@"
    exit 1
}

require_commands() {
    local tool
    local missing=()
    for tool in "$@"; do
        command -v "$tool" >/dev/null || missing+=("$tool")
    done
    if (( ${#missing[@]} )); then
        die "Missing required commands: ${missing[*]}"
    fi
}

matches_sha256() {
    local path=$1 actual expected
    shift
    actual=$(sha256sum < "$path") || return 1
    for expected in "$@"; do
        [[ ${actual%% *} == "$expected" ]] && return 0
    done
    return 1
}

# Keep the lock in the wrapper for the lifetime of setup or the session.
lock_runtime() {
    local path=$1 mode=${2:---exclusive}
    exec 9>"$path" || die "Cannot open runtime lock $path."
    flock --nonblock "$mode" 9 ||
        die "$APP_NAME or setup is already using this checkout. Close it and try again."
}
