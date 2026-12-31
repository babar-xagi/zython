/* Build-time input only. Compile with the candidate's own PY_CORE_CFLAGS. */
#include "Python.h"
#include "pycore_getopt.h"
#include <errno.h>
#include <stddef.h>

#if defined(Py_GIL_DISABLED) || !defined(HAVE_GCC_ASM_FOR_X87) || !defined(__GLIBC__)
#error "Zython core requires the GIL-enabled x86-64 glibc build with x87"
#endif
_Static_assert(sizeof(long) == 8 && sizeof(wchar_t) == 4 && sizeof(Py_ssize_t) == 8, "unsupported ABI");
_Static_assert(sizeof(struct _PyOS_GetOpt) == 48 && offsetof(struct _PyOS_GetOpt, argv) == 40, "getopt layout");

static void emit(const char *key, const char *value)
{
    printf("pub const %s = \"", key);
    while (*value) {
        printf("\\x%02x", (unsigned char)*value++);
    }
    puts("\";");
}

int main(void)
{
    emit("version", PY_VERSION);
    printf("pub const hex_version = %lu;\n", (unsigned long)PY_VERSION_HEX);
    emit("platform", PLATFORM);
#if defined(_Py_COMPILER)
    emit("compiler", _Py_COMPILER);
#elif defined(COMPILER)
    emit("compiler", COMPILER);
#elif defined(__clang__)
    emit("compiler", "[Clang " __clang_version__ "]");
#else
    emit("compiler", "[GCC " __VERSION__ "]");
#endif
    return 0;
}
