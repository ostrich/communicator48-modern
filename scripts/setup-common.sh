# shellcheck shell=bash
# Download and installation helpers. Source common.sh first.

setup_step() {
    setup_phase=$1
    status "$setup_phase"
}

setup_error() {
    local code=$1
    error "$APP_NAME setup failed during: $setup_phase (exit status $code)."
    exit "$code"
}

begin_setup() {
    setup_step "Setting up $APP_NAME"
    trap 'setup_error "$?"' ERR
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
}

verify_sha256() {
    local path=$1
    shift
    if [[ ! -f "$path" || ! -r "$path" ]]; then
        error "Cannot read $path."
        return 1
    fi
    if ! matches_sha256 "$path" "$@"; then
        error "SHA-256 verification failed for $path. Check that you have the correct file."
        return 1
    fi
}

fetch_verified() {
    local url=$1 destination=$2 checksum=$3
    local download=$stage/download code
    local progress=(--silent --show-error)

    if [[ -f "$destination" ]] && matches_sha256 "$destination" "$checksum" 2>/dev/null; then
        status "Using cached ${destination##*/}"
        return 0
    fi
    if [[ -e "$destination" ]]; then
        warn "Replacing invalid cache entry $destination."
    fi
    if ! command -v curl >/dev/null; then
        error "Install curl to download ${destination##*/}."
        return 1
    fi
    [[ ! -t 2 ]] || progress=(--progress-bar --show-error)
    status "Downloading ${destination##*/}"
    curl --fail --location --retry 2 "${progress[@]}" --output "$download" "$url" || {
        code=$?
        error "Could not download $url."
        return "$code"
    }
    if ! matches_sha256 "$download" "$checksum"; then
        error "SHA-256 verification failed for ${destination##*/} from $url."
        return 1
    fi
    mv -fT -- "$download" "$destination" || return
    status "Verified ${destination##*/}"
}

# An explicit path is relative to the caller's directory, even when setup
# changes directory. An explicitly empty override is an invalid path.
local_media() {
    local variable=$1 filename=$2
    if [[ -v $variable ]]; then
        media_path=${!variable}
        if [[ -z "$media_path" ]]; then
            error "$variable is empty. Set it to the path to $filename."
            return 2
        fi
        [[ "$media_path" == /* ]] || media_path=$caller_dir/$media_path
        if [[ ! -f "$media_path" || ! -r "$media_path" ]]; then
            error "Cannot read $media_path. Check $variable."
            return 2
        fi
    elif [[ -e "$root/$filename" || -L "$root/$filename" ]]; then
        media_path=$root/$filename
        if [[ ! -f "$media_path" || ! -r "$media_path" ]]; then
            error "Cannot read $media_path."
            return 2
        fi
    else
        return 1
    fi
    status "Using local media $media_path"
}

resolve_media() {
    local variable=$1 filename=$2 url=$3 destination=$4 checksum=$5
    local result
    if local_media "$variable" "$filename"; then
        verify_sha256 "$media_path" "$checksum"
    else
        result=$?
        (( result == 1 )) || return "$result"
        fetch_verified "$url" "$destination" "$checksum" || return
        media_path=$destination
    fi
}

extract_deb_data() {
    local archive=$1 destination=$2
    mkdir -p -- "$destination" || return
    ar p "$archive" data.tar.gz |
        tar -xzf - --no-same-owner --no-same-permissions -C "$destination"
}

# Keep the public runtime link stable until all staging and validation finish.
begin_versioned_runtime() {
    local directory=$1
    previous_runtime=$(readlink "$directory/runtime" || true)
    mkdir -p "$directory/runtimes"
    stage=$(mktemp -d "$directory/runtimes/runtime.XXXXXXXX")
    runtime_target=runtimes/${stage##*/}
    versioned_runtime_dir=$directory
    trap cleanup_versioned_runtime EXIT
}

cleanup_versioned_runtime() {
    if [[ "$(readlink "$versioned_runtime_dir/runtime" || true)" != "$runtime_target" ]]; then
        rm -rf -- "$stage"
    fi
}

publish_versioned_runtime() {
    local directory=$1
    ln -s "$runtime_target" "$stage/runtime-link"
    mv -fT -- "$stage/runtime-link" "$directory/runtime"
    # Only remove generations allocated by begin_versioned_runtime.
    if [[ "$previous_runtime" =~ ^runtimes/runtime\.[[:alnum:]]{8}$ ]]; then
        rm -rf -- "$directory/$previous_runtime" ||
            warn "Could not remove the previous runtime at $directory/$previous_runtime."
    fi
}

# Install several paths under one runtime lock. On a failed move or a caught
# signal, cleanup restores any old paths already moved out of the way.
install_sources=()
install_targets=()
install_committed=false

publish_paths() {
    local from=$1 to=$2 path index=0
    shift 2
    mkdir -- "$stage/previous"
    for path in "$@"; do
        install_sources[index]=$from/$path
        install_targets[index]=$to/$path
        if [[ -e "$to/$path" || -L "$to/$path" ]]; then
            mv -T -- "$to/$path" "$stage/previous/$index" || return
        fi
        mv -T -- "$from/$path" "$to/$path" || return
        index=$((index + 1))
    done
    install_committed=true
}

cleanup_setup() {
    local index target failed=false
    if [[ $install_committed == false ]]; then
        for index in "${!install_targets[@]}"; do
            target=${install_targets[index]}
            if [[ ! -e "${install_sources[index]}" && ! -L "${install_sources[index]}" ]]; then
                mv -T -- "$target" "${install_sources[index]}" || { failed=true; continue; }
            fi
            if [[ -e "$stage/previous/$index" || -L "$stage/previous/$index" ]]; then
                mv -T -- "$stage/previous/$index" "$target" || failed=true
            fi
        done
    fi
    if "$failed"; then
        error "Rollback was incomplete. Recover the previous files from $stage/previous."
    else
        rm -rf -- "$stage"
    fi
}

setup_ready() {
    status "Ready. Run ./$1"
}
