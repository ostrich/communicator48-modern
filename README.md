# communicator48-modern

Run Netscape Communicator 4.8 on modern Linux.

```bash
./setup.sh
./run-communicator.sh
```

Setup downloads Communicator 4.8 and its dependencies. [Netscape FTP mirror](https://ftp.zx.net.nz/pub/mirror/ftp.netscape.com/pub/communicator/english/4.8/unix/supported/linux22/complete_install/communicator-v48-us.x86-unknown-linux2.2.tar.gz)

If you already have the archive, put `communicator-v48-us.x86-unknown-linux2.2.tar.gz` in the repo directory or run `COMMUNICATOR_ARCHIVE=/path/to/archive.tar.gz ./setup.sh`.

## What it does

- verifies the downloaded archives before extraction
- stages the browser and its 32-bit runtime under `compat/runtime/`, keeping the previous runtime available if setup fails
- preloads a shim to skip the startup screen sample while keeping the original executable intact
- launches Communicator inside `bwrap` with a local state directory under `state/`
- temporarily adds bundled `misc`, `75dpi`, and `100dpi` bitmap font paths before startup and removes them again on exit

## Requirements

- Linux with 32-bit x86 execution enabled
- a working X11 display or Xwayland session
- `bash`, `curl`, `ar`, `find`, `tar`, `gzip`, `sha256sum`, `flock`, and `setsid`
- GCC with 32-bit code generation and GNU binutils to build the shim
- `bwrap` (`bubblewrap`) to launch the isolated runtime
- optional: `xset` to register the bundled bitmap fonts with the X server
  - Common package names: `xorg-xset` on Arch, `x11-xserver-utils` on Debian/Ubuntu, `xset` on Fedora.

## Notes

- This is a compatibility hack, not a period-correct environment.
- Modern HTTPS is still mostly out of scope. Plain HTTP and very simple sites are the realistic target.
- The launcher writes a compatibility `nsswitch.conf` under `compat/etc/` and uses the host’s `/etc/hosts`.
- Each checkout allows one browser launcher or setup process at a time. Open additional windows from within Communicator.
- `MOZILLA_NO_ASYNC_DNS=True` is enabled by default. Override it if you specifically want to test Communicator's built-in async DNS behavior.

## Compatibility proxies

If you want to reach more of the modern web, run a compatibility proxy on another machine or locally and point Communicator at it as an HTTP proxy.

- WebOne: <https://github.com/atauenis/webone>
- WRP (Web Rendering Proxy): <https://github.com/tenox7/wrp>
