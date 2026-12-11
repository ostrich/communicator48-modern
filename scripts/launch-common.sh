# shellcheck shell=bash
# X11 and child process helpers. Source common.sh first.

require_runtime() {
    local check=$1 path=$2
    if ! test "$check" "$path"; then
        die "Missing or unusable runtime file $path. Run ./setup.sh."
    fi
}

require_display() {
    [[ -n ${DISPLAY:-} ]] || die "Start this launcher from an X11 or Xwayland session (DISPLAY is unset)."
}

local_x_socket() {
    if [[ ! ${DISPLAY:-} =~ ^(unix)?:([0-9]+)(\.[0-9]+)?$ ]]; then
        die "Use a local X11 or Xwayland display."
    fi
    local socket=/tmp/.X11-unix/X${BASH_REMATCH[2]}
    [[ -S "$socket" ]] || die "Local X11 socket is missing at $socket."
    printf '%s\n' "$socket"
}

use_host_xauthority() {
    XAUTHORITY=${XAUTHORITY:-$HOME/.Xauthority}
    [[ "$XAUTHORITY" == /* ]] || XAUTHORITY=$PWD/$XAUTHORITY
    export XAUTHORITY
}

find_loader() {
    local candidate
    for candidate in "$@"; do
        if [[ -x "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    die "Install your distribution's 32-bit glibc loader (looked for $*)."
}

added_fonts=()

register_fonts() {
    local font_paths path
    if ! command -v xset >/dev/null; then
        warn "Install xset to register the bundled X11 fonts."
        return 0
    fi
    if ! font_paths=$(xset q | awk '/^Font Path:/ { getline; sub(/^[[:space:]]+/, ""); print }'); then
        warn "Could not query the X11 font path."
        return 0
    fi
    for path in "$@"; do
        if [[ ! -d "$path" ]]; then
            warn "Bundled X11 font directory is missing at $path."
        elif [[ ",$font_paths," != *",$path,"* ]]; then
            if xset +fp "$path" >/dev/null; then
                added_fonts+=("$path")
            else
                warn "Could not register X11 fonts at $path."
            fi
        fi
    done
    if (( ${#added_fonts[@]} )); then
        xset fp rehash >/dev/null || warn "Could not refresh the X11 font path."
    fi
}

unregister_fonts() {
    local path
    for path in "${added_fonts[@]}"; do
        xset -fp "$path" >/dev/null || warn "Could not remove X11 font path $path."
    done
    if (( ${#added_fonts[@]} )); then
        xset fp rehash >/dev/null || warn "Could not refresh the X11 font path."
    fi
}

stop_application() {
    local code=$1 attempt target
    stop_code=$code
    [[ -n "$child" ]] || return 0
    target=$child
    [[ "$mode" != group ]] || target=-$child
    trap '' HUP INT TERM

    kill -TERM -- "$target" 2>/dev/null || kill -TERM "$child" 2>/dev/null || true
    for ((attempt = 0; attempt < 50; ++attempt)); do
        if ! kill -0 -- "$target" 2>/dev/null && ! kill -0 "$child" 2>/dev/null; then
            break
        fi
        sleep 0.1
    done
    if kill -0 -- "$target" 2>/dev/null || kill -0 "$child" 2>/dev/null; then
        warn "$APP_NAME did not stop after SIGTERM. Sending SIGKILL."
        kill -KILL -- "$target" 2>/dev/null || kill -KILL "$child" 2>/dev/null || true
    fi
    wait "$child" 2>/dev/null || true
    exit "$code"
}

run_application() {
    local mode=$1 child= stop_code=0 code
    shift
    trap 'stop_application 129' HUP
    trap 'stop_application 130' INT
    trap 'stop_application 143' TERM
    status "Starting $APP_NAME"
    (( stop_code == 0 )) || exit "$stop_code"
    "$@" <&0 7>&- 9>&- &
    child=$!
    if (( stop_code != 0 )); then
        stop_application "$stop_code"
    fi
    code=0
    wait "$child" || code=$?
    trap - HUP INT TERM
    if (( code != 0 )); then
        error "$APP_NAME exited with status $code."
    fi
    return "$code"
}
