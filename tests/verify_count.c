/* Linux-only verification. See reports/phase-1.md for both link commands. */
#include <stddef.h>
#include <stdio.h>
#include <sys/mman.h>
#include <unistd.h>

#ifdef TRACE_COUNT
size_t __real_zython_count_u8(const unsigned char *, size_t, unsigned char);

size_t
__wrap_zython_count_u8(const unsigned char *s, size_t n, unsigned char c)
{
    if (c == 253) {
        fprintf(stderr, "hit %zu\n", n);
    }
    return __real_zython_count_u8(s, n, c);
}
#else
typedef ptrdiff_t Py_ssize_t;
#define STRINGLIB_CHAR char
#define STRINGLIB(x) x
#include "oracle.h"  /* Extracted from the pinned C source at test time. */

size_t zython_count_u8(const unsigned char *, size_t, unsigned char);

int
main(void)
{
    long page = sysconf(_SC_PAGESIZE);
    if (page <= 0) {
        return 2;
    }
    size_t limit = 4 * (size_t)page;
    unsigned char *p = mmap(NULL, limit + page, PROT_READ | PROT_WRITE,
                            MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED || mprotect(p + limit, page, PROT_NONE)) {
        return 2;
    }
    for (size_t i = 0; i < limit; i++) {
        p[i] = (unsigned char)(i * 43);
    }
    for (size_t n = 0; n <= limit; n++) {
        const unsigned char *buf = p + limit - n;
        size_t expected = count_char_no_maxcount((const char *)buf, n, (char)n);
        if (expected != zython_count_u8(buf, n, (unsigned char)n)) {
            fprintf(stderr, "count mismatch at length %zu\n", n);
            return 1;
        }
    }
    printf("Checked %zu lengths up to the guard page\n", limit + 1);
    return munmap(p, limit + page) != 0;
}
#endif
