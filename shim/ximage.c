/* This shim links against the bundled glibc, independently of host headers. */
extern void *dlsym(void *handle, const char *name);
extern int unsetenv(const char *name);

#define RTLD_NEXT ((void *)-1)

typedef void *(*xgetimage_fn)(void *, unsigned long, int, int, unsigned int,
                             unsigned int, unsigned long, int);

__attribute__((constructor))
static void clear_preload(void)
{
  /* The loader has already loaded the shim. Avoid passing it to helpers. */
  unsetenv("LD_PRELOAD");
}

void *XGetImage(void *display, unsigned long drawable, int x, int y,
                unsigned int width, unsigned int height, unsigned long planes, int format)
{
  const unsigned long caller =
      (unsigned long)__builtin_extract_return_addr(__builtin_return_address(0));

  /* The pinned executable tolerates NULL at this startup call site.
     Xwayland can reject its read from the root window. */
  if (caller == 0x082c2316UL) {
    return 0;
  }

  xgetimage_fn original = (xgetimage_fn)dlsym(RTLD_NEXT, "XGetImage");
  return original ? original(display, drawable, x, y, width, height, planes, format) : 0;
}
