#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPAT_DIR="$ROOT_DIR/compat"
RUNTIME_ETC_DIR="$COMPAT_DIR/etc"
STATE_HOME="$ROOT_DIR/state"
ADDED_FONT_PATHS=()
browser_pid=
stop_code=0

add_font_path() {
  local path="$1"
  local font_paths
  if [[ -d "$path" ]]; then
    font_paths="$(xset q 2>/dev/null | awk '/^Font Path:/ { getline; sub(/^[[:space:]]+/, ""); print }')" || return 0
    [[ ",$font_paths," == *",$path,"* ]] && return 0
    if xset +fp "$path" >/dev/null 2>&1; then
      ADDED_FONT_PATHS+=("$path")
    fi
  fi
}

cleanup_font_paths() {
  local path
  for path in "${ADDED_FONT_PATHS[@]}"; do
    xset -fp "$path" >/dev/null 2>&1 || true
  done
  if (( ${#ADDED_FONT_PATHS[@]} )); then
    xset fp rehash >/dev/null 2>&1 || true
  fi
}

stop_browser() {
  local attempt
  stop_code=$1
  if [[ -n "$browser_pid" ]]; then
    trap '' HUP INT TERM
    kill -TERM -- "-$browser_pid" 2>/dev/null || kill -TERM "$browser_pid" 2>/dev/null || true
    for (( attempt=0; attempt<50; ++attempt )); do
      if ! kill -0 -- "-$browser_pid" 2>/dev/null && ! kill -0 "$browser_pid" 2>/dev/null; then
        break
      fi
      sleep 0.1
    done
    if kill -0 -- "-$browser_pid" 2>/dev/null || kill -0 "$browser_pid" 2>/dev/null; then
      printf 'Communicator did not exit after SIGTERM. Stopping it now.\n' >&2
      kill -KILL -- "-$browser_pid" 2>/dev/null || kill -KILL "$browser_pid" 2>/dev/null || true
    fi
    wait "$browser_pid" 2>/dev/null || true
    exit "$stop_code"
  fi
}

if [[ ! -d "$COMPAT_DIR" ]]; then
  printf 'Run ./setup.sh first.\n' >&2
  exit 1
fi
for tool in bwrap flock setsid; do
  command -v "$tool" >/dev/null || { printf 'Missing required command: %s\n' "$tool" >&2; exit 1; }
done
exec 9>"$COMPAT_DIR/.runtime.lock"
flock -n 9 || { printf 'Communicator or setup is already running in this checkout.\n' >&2; exit 1; }

runtime="$COMPAT_DIR/runtime"
APP_DIR="$runtime/app"
GLIBC_DIR="$runtime/glibc"
X11_DIR="$runtime/x11"
FONT_ROOT="$runtime/fonts"
NETSCAPE_BIN="$APP_DIR/netscape"
LOADER="$GLIBC_DIR/ld-linux.so.2"
LIBRARY_PATH="$runtime/lib:$GLIBC_DIR"
# A relative path keeps the old loader's preload list free of checkout spaces.
SHIM="./compat/runtime/shim/libcommunicator_ximage.so"

if [[ ! -x "$NETSCAPE_BIN" ]]; then
  printf 'missing %s\n' "$NETSCAPE_BIN" >&2
  printf 'run ./setup.sh first.\n' >&2
  exit 1
fi

if [[ ! -x "$LOADER" ]]; then
  printf 'missing staged loader in %s\n' "$LOADER" >&2
  printf 'run ./setup.sh first.\n' >&2
  exit 1
fi

if [[ ! -f "$X11_DIR/XKeysymDB" ]]; then
  printf 'missing X11 support data in %s\n' "$X11_DIR" >&2
  printf 'run ./setup.sh first.\n' >&2
  exit 1
fi
if [[ ! -r "$ROOT_DIR/$SHIM" ]]; then
  printf 'missing startup shim. Run ./setup.sh first.\n' >&2
  exit 1
fi

mkdir -p "$STATE_HOME" "$RUNTIME_ETC_DIR"

# Keep the caller's X11 authentication when changing HOME and the directory.
XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}"
if [[ "$XAUTHORITY" != /* ]]; then
  XAUTHORITY="$PWD/$XAUTHORITY"
fi
export XAUTHORITY
cd "$ROOT_DIR"

cat >"$RUNTIME_ETC_DIR/nsswitch.conf" <<'EOF'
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

trap 'stop_browser 130' INT
trap 'stop_browser 143' TERM
trap 'stop_browser 129' HUP
trap cleanup_font_paths EXIT

if command -v xset >/dev/null 2>&1; then
  add_font_path "$FONT_ROOT/misc"
  add_font_path "$FONT_ROOT/75dpi"
  add_font_path "$FONT_ROOT/100dpi"
  if (( ${#ADDED_FONT_PATHS[@]} )); then
    xset fp rehash >/dev/null 2>&1 || true
  fi
else
  printf 'warning: xset not found; bundled bitmap fonts were not registered, so old X font warnings may remain.\n' >&2
fi

# With job control off, setsid can use the child's PID as the process group
# for both Bubblewrap and Communicator.
set +m
(( stop_code == 0 )) || exit "$stop_code"
setsid bwrap \
  --bind / / \
  --dev-bind /dev /dev \
  --proc /proc \
  --ro-bind "$RUNTIME_ETC_DIR/nsswitch.conf" /etc/nsswitch.conf \
  --setenv HOME "$STATE_HOME" \
  --setenv MOZILLA_HOME "$APP_DIR" \
  --setenv LANG "${LANG_OVERRIDE:-C}" \
  --setenv LC_ALL "${LANG_OVERRIDE:-C}" \
  --setenv XKEYSYMDB "$X11_DIR/XKeysymDB" \
  --setenv XLOCALEDIR "/usr/share/X11/locale" \
  --setenv XNLSPATH "/usr/share/X11/locale" \
  --setenv MOZILLA_NO_ASYNC_DNS "${MOZILLA_NO_ASYNC_DNS:-True}" \
  --setenv LD_LIBRARY_PATH "$LIBRARY_PATH" \
  --setenv LD_PRELOAD "$SHIM" \
  "$LOADER" \
  --library-path "$LIBRARY_PATH" \
  "$NETSCAPE_BIN" \
  "$@" 9>&- <&0 &
browser_pid=$!
(( stop_code == 0 )) || stop_browser "$stop_code"
wait "$browser_pid"
