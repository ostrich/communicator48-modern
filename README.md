# Netscape Communicator 4.8 on modern Linux

Run the original Linux release of Netscape Communicator 4.8.

**No system-wide install.** Run setup and launch as your regular user. The scripts leave host packages and system configuration untouched. The runtime, downloads, and default app profile live in this checkout.

## Setup and launch

```sh
./setup.sh
./run-communicator.sh
```

Setup downloads Communicator 4.8 and its dependencies and caches the verified archives under `compat/archives/`. [Netscape FTP mirror](https://ftp.zx.net.nz/pub/mirror/ftp.netscape.com/pub/communicator/english/4.8/unix/supported/linux22/complete_install/communicator-v48-us.x86-unknown-linux2.2.tar.gz)

If you already have the archive, put `communicator-v48-us.x86-unknown-linux2.2.tar.gz` in the repo directory or run `COMMUNICATOR_ARCHIVE=/path/to/archive.tar.gz ./setup.sh`.

## Requirements

- Linux with 32-bit x86 execution enabled
- a working X11 display or Xwayland session
- Setup needs Bash, GNU binutils, GCC with 32-bit code generation, `ar`, `tar`, `gzip`, `sha256sum`, and `flock`. Install `curl` for automatic downloads.
- The launcher needs `bwrap` (bubblewrap), `flock`, and `setsid`.
- optional: `xset` to register the bundled bitmap fonts with the X server
  - Common package names: `xorg-xset` on Arch, `x11-xserver-utils` on Debian/Ubuntu, `xset` on Fedora.

## Using Communicator

- Start with a simple HTTP page. Expect most modern HTTPS sites to be incompatible.
- Preferences and cache live under `state/` in the checkout.
- Each checkout allows one browser launcher or setup process at a time. Open additional windows from within Communicator.
- `MOZILLA_NO_ASYNC_DNS=True` is enabled by default. Override it if you specifically want to test Communicator's built-in async DNS behavior.

## Compatibility proxies

If you want to reach more of the modern web, run a compatibility proxy on another machine or locally and point Communicator at it as an HTTP proxy.

- WebOne: <https://github.com/atauenis/webone>
- WRP (Web Rendering Proxy): <https://github.com/tenox7/wrp>

## How it works

Setup verifies the original archive and Debian packages, then stages the untouched browser, 32-bit glibc, X11 libraries, and bitmap fonts under `compat/runtime/`. A preload shim built against the bundled glibc skips one incompatible startup screen sample. Other image reads still go through Xlib.

The launcher runs the bundled loader through bubblewrap with a compatible `nsswitch.conf` and the host's `/etc/hosts`. Communicator can access host files with your user permissions. The launcher temporarily adds the bundled bitmap font paths to the X server.
