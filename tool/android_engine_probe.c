// Android native smoke test. The engine uses Dart FFI and needs no Java VM.
#include <dlfcn.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: %s library.so symbol [symbol ...]\n", argv[0]);
        return 2;
    }
    void *engine = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!engine) {
        fprintf(stderr, "dlopen: %s\n", dlerror());
        return 1;
    }
    for (int i = 2; i < argc; ++i) {
        if (!dlsym(engine, argv[i])) {
            fprintf(stderr, "dlsym(%s): %s\n", argv[i], dlerror());
            dlclose(engine);
            return 1;
        }
    }
    // This generated function has no arguments and requires no Dart runtime.
    int32_t (*content_hash)(void) = dlsym(engine, "frb_get_rust_content_hash");
    if (!content_hash) {
        fprintf(stderr, "FRB hash unavailable: %s\n", dlerror());
        dlclose(engine);
        return 1;
    }
    int32_t result = content_hash();
    if (dlclose(engine) != 0) {
        fprintf(stderr, "dlclose: %s\n", dlerror());
        return 1;
    }
    printf("{\"exports\":%d,\"contentHash\":%" PRId32 ",\"pageSize\":%d}\n",
           argc - 2, result, getpagesize());
    return 0;
}
