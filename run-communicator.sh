#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
APP_NAME='Netscape Communicator 4.8'
source "$root/scripts/common.sh"
source "$root/scripts/launch-common.sh"

compat_dir="$root/compat"
runtime_etc_dir="$compat_dir/etc"
state_home="$root/state"
require_runtime -d "$compat_dir"
require_commands bwrap flock setsid
require_display
lock_runtime "$compat_dir/.runtime.lock"

runtime="$compat_dir/runtime"
app_dir="$runtime/app"
glibc_dir="$runtime/glibc"
x11_dir="$runtime/x11"
font_root="$runtime/fonts"
netscape_bin="$app_dir/netscape"
loader="$glibc_dir/ld-linux.so.2"
library_path="$runtime/lib:$glibc_dir"
# A relative path keeps the old loader's preload list free of checkout spaces.
shim="./compat/runtime/shim/libcommunicator_ximage.so"

require_runtime -x "$netscape_bin"
require_runtime -x "$loader"
require_runtime -r "$x11_dir/XKeysymDB"
require_runtime -r "$root/$shim"

mkdir -p "$state_home" "$runtime_etc_dir"

# Keep the caller's X11 authentication when changing HOME and the directory.
use_host_xauthority
cd "$root"

cat >"$runtime_etc_dir/nsswitch.conf" <<'EOF'
hosts: files dns
passwd: files
group: files
shadow: files
networks: files
protocols: files
services: files
ethers: files
rpc: files
EOF

trap unregister_fonts EXIT
register_fonts "$font_root"/{misc,75dpi,100dpi}

# Keep the browser and bubblewrap in one session for signal forwarding.
set +m
run_application group setsid bwrap \
    --bind / / \
    --dev-bind /dev /dev \
    --proc /proc \
    --ro-bind "$runtime_etc_dir/nsswitch.conf" /etc/nsswitch.conf \
    --setenv HOME "$state_home" \
    --setenv MOZILLA_HOME "$app_dir" \
    --setenv LANG "${LANG_OVERRIDE:-C}" \
    --setenv LC_ALL "${LANG_OVERRIDE:-C}" \
    --setenv XKEYSYMDB "$x11_dir/XKeysymDB" \
    --setenv XLOCALEDIR "/usr/share/X11/locale" \
    --setenv XNLSPATH "/usr/share/X11/locale" \
    --setenv MOZILLA_NO_ASYNC_DNS "${MOZILLA_NO_ASYNC_DNS:-True}" \
    --setenv LD_LIBRARY_PATH "$library_path" \
    --setenv LD_PRELOAD "$shim" \
    "$loader" \
    --library-path "$library_path" \
    "$netscape_bin" \
    "$@"
