#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMMUNICATOR_ARCHIVE_NAME="communicator-v48-us.x86-unknown-linux2.2.tar.gz"
COMMUNICATOR_ARCHIVE_URL="https://ftp.zx.net.nz/pub/mirror/ftp.netscape.com/pub/communicator/english/4.8/unix/supported/linux22/complete_install/$COMMUNICATOR_ARCHIVE_NAME"
COMMUNICATOR_ARCHIVE_SHA256="4aadd9ddffaf68df1142d32aa1aba418399e5b9fa52cbafe2dc212813e9aca82"
COMMUNICATOR_BIN_SHA256="ba65c9cba38f32ad35d57f89a1b0526ceb008184c309fa74dd09e9a876d73b76"
COMPAT_DIR="$ROOT_DIR/compat"
DEB_ARCHIVE_DIR="$COMPAT_DIR/archives/debs"
RUNTIMES_DIR="$COMPAT_DIR/runtimes"
CURRENT_RUNTIME="$COMPAT_DIR/runtime"

BASE_URL="https://archive.debian.org/debian"
PACKAGES=(
  "xlibs pool/main/x/xfree86/xlibs_4.1.0-16woody6_i386.deb 834e2e922a34fc7f4cbceb310a2b70579437ee3b2f83704c41252a48c0dcad56"
  "libstdcxx pool/main/e/egcs1.1/libstdc++2.9-glibc2.1_2.91.66-4_i386.deb 1e71b4caa8d408dde0d3669e474905844e45c2bfc121e96840f0bf2437c6d1bd"
  "libc6 pool/main/g/glibc/libc6_2.3.6.ds1-13etch10+b1_i386.deb 84222fbeea2b23d20a23d1fe5f32cd59a099edfdfa2cb0c3c1777665a62a2e93"
  "xfonts-base dists/slink/main/binary-i386/x11/xfonts-base_3.3.2.3a-11.deb 12357377bc06244677df4c97841b6832e07598959d0847f4c10312bf0d2f3ed9"
  "xfonts-75dpi dists/slink/main/binary-i386/x11/xfonts-75dpi_3.3.2.3a-11.deb 52462c6baad7d3aa030591cda3ab8bc80cd179dc78f3814d5f94c445e9fa4ef1"
  "xfonts-100dpi dists/slink/main/binary-i386/x11/xfonts-100dpi_3.3.2.3a-11.deb f0109ca73d78cf9f98614bbf534c8b7d7b90791caaded295a766c762f88d5bc5"
)

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    printf 'missing required command: %s\n' "$1" >&2
    exit 1
  }
}

verify_sha256() {
  local path="$1"
  local expected="$2"
  local actual

  actual="$(sha256sum < "$path")" || return 1
  actual="${actual%% *}"
  if [[ "$actual" != "$expected" ]]; then
    printf 'checksum mismatch for %s\n' "$path" >&2
    printf 'expected: %s\n' "$expected" >&2
    printf 'actual:   %s\n' "$actual" >&2
    return 1
  fi
}

fetch_verified() {
  local url="$1"
  local dest="$2"
  local checksum="$3"
  local download="$BUILD_DIR/${dest##*/}"

  if [[ -f "$dest" ]] && verify_sha256 "$dest" "$checksum" 2>/dev/null; then
    return 0
  fi
  printf 'downloading %s\n' "${dest##*/}"
  curl -fL "$url" -o "$download"
  verify_sha256 "$download" "$checksum"
  mv -fT -- "$download" "$dest"
}

extract_deb_data() {
  local deb="$1"
  local dest="$2"

  mkdir -p "$dest/pkg" "$dest/root"
  (
    cd "$dest/pkg"
    ar x "$deb"
  )
  tar -xzf "$dest/pkg/data.tar.gz" -C "$dest/root"
}

stage_if_present() {
  local src="$1"
  local dest_dir="$2"

  if [[ -e "$src" ]]; then
    cp -a "$src" "$dest_dir/"
  fi
}

print_staged_entries() {
  local label="$1"
  local dir="$2"

  printf '\n%s in %s\n' "$label" "$dir"
  find "$dir" -mindepth 1 -maxdepth 1 | sort
}

need_cmd curl
need_cmd ar
need_cmd tar
need_cmd find
need_cmd flock
need_cmd gcc
need_cmd gzip
need_cmd ld
need_cmd sha256sum
mkdir -p "$DEB_ARCHIVE_DIR" "$RUNTIMES_DIR"
exec 9>"$COMPAT_DIR/.runtime.lock"
flock -n 9 || { printf 'Close Communicator and wait for any other setup to finish.\n' >&2; exit 1; }

previous_runtime="$(readlink "$CURRENT_RUNTIME" || true)"
stage="$(mktemp -d "$RUNTIMES_DIR/runtime.XXXXXXXX")"
runtime_target="runtimes/${stage##*/}"
cleanup_stage() {
  if [[ "$(readlink "$CURRENT_RUNTIME" || true)" != "$runtime_target" ]]; then
    rm -rf -- "$stage"
  fi
}
trap cleanup_stage EXIT

BUILD_DIR="$stage/build"
LIB_DIR="$stage/lib"
GLIBC_DIR="$stage/glibc"
X11_DIR="$stage/x11"
FONT_DIR="$stage/fonts"
APP_DIR="$stage/app"
SHIM_DIR="$stage/shim"
mkdir -p "$BUILD_DIR/payload" "$LIB_DIR" "$GLIBC_DIR" "$X11_DIR" "$FONT_DIR" "$APP_DIR" "$SHIM_DIR"

browser_archive="${COMMUNICATOR_ARCHIVE:-$ROOT_DIR/$COMMUNICATOR_ARCHIVE_NAME}"
if [[ -f "$browser_archive" ]]; then
  verify_sha256 "$browser_archive" "$COMMUNICATOR_ARCHIVE_SHA256"
elif [[ -n "${COMMUNICATOR_ARCHIVE:-}" ]]; then
  printf 'missing Communicator archive: %s\n' "$browser_archive" >&2
  exit 1
else
  browser_archive="$COMPAT_DIR/archives/$COMMUNICATOR_ARCHIVE_NAME"
  fetch_verified "$COMMUNICATOR_ARCHIVE_URL" "$browser_archive" "$COMMUNICATOR_ARCHIVE_SHA256"
fi

for package in "${PACKAGES[@]}"; do
  read -r component relpath checksum <<< "$package"
  archive="$DEB_ARCHIVE_DIR/${relpath##*/}"
  fetch_verified "$BASE_URL/$relpath" "$archive" "$checksum"
  extract_deb_data "$archive" "$BUILD_DIR/$component"
done

tar -xzf "$browser_archive" -C "$BUILD_DIR/payload"
gzip -dc "$BUILD_DIR/payload"/communicator-v48.x86-unknown-linux2.2/netscape-v48.nif | tar -xf - -C "$APP_DIR"

for name in \
  libICE.so.6 libICE.so.6.3 \
  libSM.so.6 libSM.so.6.0 \
  libX11.so.6 libX11.so.6.2 \
  libXext.so.6 libXext.so.6.4 \
  libXmu.so.6 libXmu.so.6.2 \
  libXpm.so.4 libXpm.so.4.11 \
  libXt.so.6 libXt.so.6.0
do
  stage_if_present "$BUILD_DIR/xlibs/root/usr/X11R6/lib/$name" "$LIB_DIR"
done

stage_if_present "$BUILD_DIR/libstdcxx/root/usr/lib/libstdc++-libc6.1-1.so.2" "$LIB_DIR"
stage_if_present "$BUILD_DIR/libstdcxx/root/usr/lib/libstdc++-2-libc6.1-1-2.9.0.so" "$LIB_DIR"

cp -a "$BUILD_DIR/libc6/root/lib/." "$GLIBC_DIR/"

if [[ -f "$GLIBC_DIR/ld-linux.so.2" ]]; then
  chmod +x "$GLIBC_DIR/ld-linux.so.2"
fi

stage_if_present "$BUILD_DIR/xlibs/root/usr/X11R6/lib/X11/XKeysymDB" "$X11_DIR"
stage_if_present "$APP_DIR/XKeysymDB" "$X11_DIR"
cp -a "$BUILD_DIR/xfonts-base/root/usr/X11R6/lib/X11/fonts/misc" "$FONT_DIR/"
cp -a "$BUILD_DIR/xfonts-75dpi/root/usr/X11R6/lib/X11/fonts/75dpi" "$FONT_DIR/"
cp -a "$BUILD_DIR/xfonts-100dpi/root/usr/X11R6/lib/X11/fonts/100dpi" "$FONT_DIR/"

for library in libICE.so.6 libSM.so.6 libX11.so.6 libXext.so.6 libXmu.so.6 libXpm.so.4 libXt.so.6 libstdc++-libc6.1-1.so.2; do
  if [[ ! -r "$LIB_DIR/$library" ]]; then
    printf 'missing staged library: %s\n' "$library" >&2
    exit 1
  fi
done
if [[ ! -x "$APP_DIR/netscape" || ! -x "$GLIBC_DIR/ld-linux.so.2" || ! -r "$X11_DIR/XKeysymDB" ]]; then
  printf 'incomplete Communicator runtime\n' >&2
  exit 1
fi

# The shim checks a call address in the original executable and must use the
# bundled loader's ABI, including the old libdl symbol versions.
verify_sha256 "$APP_DIR/netscape" "$COMMUNICATOR_BIN_SHA256"
gcc -m32 -Os -fPIC -ffreestanding -fno-stack-protector -Wall -Wextra \
  -mpreferred-stack-boundary=2 -mincoming-stack-boundary=2 \
  -c "$ROOT_DIR/shim/ximage.c" -o "$BUILD_DIR/ximage.o"
ld -m elf_i386 -shared --no-undefined -o "$SHIM_DIR/libcommunicator_ximage.so" \
  "$BUILD_DIR/ximage.o" "$GLIBC_DIR/libdl.so.2" "$GLIBC_DIR/libc.so.6" "$GLIBC_DIR/ld-linux.so.2"

rm -rf -- "$BUILD_DIR"
ln -s "$runtime_target" "$stage/runtime-link"
mv -fT -- "$stage/runtime-link" "$CURRENT_RUNTIME"
if [[ "$previous_runtime" =~ ^runtimes/runtime\.[[:alnum:]]{8}$ ]]; then
  rm -rf -- "${COMPAT_DIR:?}/${previous_runtime:?}"
fi

print_staged_entries "compat libraries staged" "$CURRENT_RUNTIME/lib"
print_staged_entries "local glibc staged" "$CURRENT_RUNTIME/glibc"
print_staged_entries "X11 support data staged" "$CURRENT_RUNTIME/x11"
print_staged_entries "bitmap fonts staged" "$CURRENT_RUNTIME/fonts"
print_staged_entries "communicator staged" "$CURRENT_RUNTIME/app"
