// Sends the app's keychain calls to Hush's own storage, and starts Hush before the app runs.
#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>

extern OSStatus hush_add(CFDictionaryRef, CFTypeRef *);
extern OSStatus hush_copy(CFDictionaryRef, CFTypeRef *);
extern OSStatus hush_update(CFDictionaryRef, CFDictionaryRef);
extern OSStatus hush_delete(CFDictionaryRef);
extern void hush_start(void);

#define REPLACE(new, old) \
  __attribute__((used, section("__DATA,__interpose"))) static struct { const void *a, *b; } r_##old = {(const void *)new, (const void *)old};
REPLACE(hush_add, SecItemAdd)
REPLACE(hush_copy, SecItemCopyMatching)
REPLACE(hush_update, SecItemUpdate)
REPLACE(hush_delete, SecItemDelete)

__attribute__((constructor)) static void start(void) { hush_start(); }
