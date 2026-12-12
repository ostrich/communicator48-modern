#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

caller_dir=$PWD
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
APP_NAME='Netscape Communicator 4.8'
source "$root/scripts/common.sh"
source "$root/scripts/setup-common.sh"

COMMUNICATOR_ARCHIVE_NAME="communicator-v48-us.x86-unknown-linux2.2.tar.gz"
COMMUNICATOR_ARCHIVE_URL="https://ftp.zx.net.nz/pub/mirror/ftp.netscape.com/pub/communicator/english/4.8/unix/supported/linux22/complete_install/$COMMUNICATOR_ARCHIVE_NAME"
COMMUNICATOR_ARCHIVE_SHA256="4aadd9ddffaf68df1142d32aa1aba418399e5b9fa52cbafe2dc212813e9aca82"
COMMUNICATOR_BIN_SHA256="ba65c9cba38f32ad35d57f89a1b0526ceb008184c309fa74dd09e9a876d73b76"
compat_dir="$root/compat"
deb_archive_dir="$compat_dir/archives/debs"

BASE_URL="https://archive.debian.org/debian"
PACKAGES=(
    "xlibs pool/main/x/xfree86/xlibs_4.1.0-16woody6_i386.deb 834e2e922a34fc7f4cbceb310a2b70579437ee3b2f83704c41252a48c0dcad56"
    "libstdcxx pool/main/e/egcs1.1/libstdc++2.9-glibc2.1_2.91.66-4_i386.deb 1e71b4caa8d408dde0d3669e474905844e45c2bfc121e96840f0bf2437c6d1bd"
    "libc6 pool/main/g/glibc/libc6_2.3.6.ds1-13etch10+b1_i386.deb 84222fbeea2b23d20a23d1fe5f32cd59a099edfdfa2cb0c3c1777665a62a2e93"
    "xfonts-base dists/slink/main/binary-i386/x11/xfonts-base_3.3.2.3a-11.deb 12357377bc06244677df4c97841b6832e07598959d0847f4c10312bf0d2f3ed9"
    "xfonts-75dpi dists/slink/main/binary-i386/x11/xfonts-75dpi_3.3.2.3a-11.deb 52462c6baad7d3aa030591cda3ab8bc80cd179dc78f3814d5f94c445e9fa4ef1"
    "xfonts-100dpi dists/slink/main/binary-i386/x11/xfonts-100dpi_3.3.2.3a-11.deb f0109ca73d78cf9f98614bbf534c8b7d7b90791caaded295a766c762f88d5bc5"
)

begin_setup
require_commands ar flock gcc gzip ld sha256sum tar
mkdir -p "$deb_archive_dir"
lock_runtime "$compat_dir/.runtime.lock"

begin_versioned_runtime "$compat_dir"

build_dir="$stage/build"
lib_dir="$stage/lib"
glibc_dir="$stage/glibc"
x11_dir="$stage/x11"
font_dir="$stage/fonts"
app_dir="$stage/app"
shim_dir="$stage/shim"
mkdir -p "$build_dir/payload" "$lib_dir" "$glibc_dir" "$x11_dir" "$font_dir" "$app_dir" "$shim_dir"

setup_step "Resolving Communicator archive"
resolve_media COMMUNICATOR_ARCHIVE "$COMMUNICATOR_ARCHIVE_NAME" "$COMMUNICATOR_ARCHIVE_URL" \
        "$compat_dir/archives/$COMMUNICATOR_ARCHIVE_NAME" "$COMMUNICATOR_ARCHIVE_SHA256"
browser_archive=$media_path

setup_step "Resolving and extracting runtime dependencies"
for package in "${PACKAGES[@]}"; do
    read -r component relpath checksum <<< "$package"
    archive="$deb_archive_dir/${relpath##*/}"
    fetch_verified "$BASE_URL/$relpath" "$archive" "$checksum"
    status "Extracting ${archive##*/}"
    extract_deb_data "$archive" "$build_dir/$component/root"
done

setup_step "Extracting Communicator"
tar -xzf "$browser_archive" -C "$build_dir/payload"
gzip -dc "$build_dir/payload"/communicator-v48.x86-unknown-linux2.2/netscape-v48.nif | tar -xf - -C "$app_dir"

setup_step "Staging the compatibility runtime"
x11_lib="$build_dir/xlibs/root/usr/X11R6/lib"
x11_libraries=(
    libICE.so.6 libICE.so.6.3
    libSM.so.6 libSM.so.6.0
    libX11.so.6 libX11.so.6.2
    libXext.so.6 libXext.so.6.4
    libXmu.so.6 libXmu.so.6.2
    libXpm.so.4 libXpm.so.4.11
    libXt.so.6 libXt.so.6.0
)
for library in "${x11_libraries[@]}"; do
    cp -a "$x11_lib/$library" "$lib_dir/"
done
cp -a "$build_dir/libstdcxx/root/usr/lib/"libstdc++-*.so* "$lib_dir/"
cp -a "$build_dir/libc6/root/lib/." "$glibc_dir/"
chmod +x "$glibc_dir/ld-linux.so.2"

# Prefer the copy shipped with Communicator when both packages supply it.
keysym_file="$x11_lib/X11/XKeysymDB"
if [[ -r "$app_dir/XKeysymDB" ]]; then
    keysym_file="$app_dir/XKeysymDB"
fi
cp -a "$keysym_file" "$x11_dir/"
cp -a "$build_dir/xfonts-base/root/usr/X11R6/lib/X11/fonts/misc" "$font_dir/"
cp -a "$build_dir/xfonts-75dpi/root/usr/X11R6/lib/X11/fonts/75dpi" "$font_dir/"
cp -a "$build_dir/xfonts-100dpi/root/usr/X11R6/lib/X11/fonts/100dpi" "$font_dir/"

setup_step "Validating the staged runtime"
for library in libICE.so.6 libSM.so.6 libX11.so.6 libXext.so.6 libXmu.so.6 libXpm.so.4 libXt.so.6 libstdc++-libc6.1-1.so.2; do
    if [[ ! -r "$lib_dir/$library" ]]; then
        die "Missing staged library $library."
    fi
done
if [[ ! -x "$app_dir/netscape" || ! -x "$glibc_dir/ld-linux.so.2" || ! -r "$x11_dir/XKeysymDB" ]]; then
    die "The staged Communicator runtime is incomplete."
fi

# The shim checks a call address in the original executable and must use the
# bundled loader's ABI, including the old libdl symbol versions.
verify_sha256 "$app_dir/netscape" "$COMMUNICATOR_BIN_SHA256"
setup_step "Building the compatibility shim"
gcc -m32 -Os -fPIC -ffreestanding -fno-stack-protector -Wall -Wextra \
    -mpreferred-stack-boundary=2 -mincoming-stack-boundary=2 \
    -c "$root/shim/ximage.c" -o "$build_dir/ximage.o"
ld -m elf_i386 -shared --no-undefined -o "$shim_dir/libcommunicator_ximage.so" \
    "$build_dir/ximage.o" "$glibc_dir/libdl.so.2" "$glibc_dir/libc.so.6" "$glibc_dir/ld-linux.so.2"

setup_step "Installing the runtime"
rm -rf -- "$build_dir"
publish_versioned_runtime "$compat_dir"
setup_ready run-communicator.sh
