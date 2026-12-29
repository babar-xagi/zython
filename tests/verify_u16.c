/* Linux-only guard page and link-time dispatch checks for two-byte counts. */
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <unistd.h>

#ifdef TRACE_COUNT
size_t __real_zython_count_u16(const uint16_t *, size_t, uint16_t);

size_t
__wrap_zython_count_u16(const uint16_t *s, size_t n, uint16_t c)
{
    if (c == 0x4e2d) {
        fprintf(stderr, "hit %zu\n", n);
    }
    return __real_zython_count_u16(s, n, c);
}
#else
typedef ptrdiff_t Py_ssize_t;
#define STRINGLIB_CHAR uint16_t
#define STRINGLIB(x) x
#include "oracle.h"

size_t zython_count_u16(const uint16_t *, size_t, uint16_t);

int
main(void)
{
    long page = sysconf(_SC_PAGESIZE);
    if (page <= 0) {
        return 2;
    }
    size_t count = 4 * (size_t)page / sizeof(uint16_t);
    uint16_t *p = mmap(NULL, 5 * page, PROT_READ | PROT_WRITE,
                       MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED || mprotect(p + count, page, PROT_NONE)) {
        return 2;
    }
    for (size_t i = 0; i < count; i++) {
        p[i] = (uint16_t)((i % 31) * 2071);
    }
    for (size_t n = 0; n <= count; n++) {
        const uint16_t *s = p + count - n;
        uint16_t needle = (uint16_t)((n % 31) * 2071);
        size_t expected = count_char_no_maxcount(s, n, needle);
        if (expected != zython_count_u16(s, n, needle)) {
            fprintf(stderr, "count mismatch at length %zu\n", n);
            return 1;
        }
    }
    printf("Checked %zu lengths up to the guard page\n", count + 1);
    return munmap(p, 5 * page) != 0;
}
#endif
