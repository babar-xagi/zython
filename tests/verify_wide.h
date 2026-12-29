/* Linux-only guard page and link-time dispatch checks for wide counts. */
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <unistd.h>

#ifdef TRACE_COUNT
size_t REAL_COUNT(const Element *, size_t, Element);

size_t
WRAP_COUNT(const Element *s, size_t n, Element c)
{
    if (c == TRACE_CHAR) {
        fprintf(stderr, "hit %zu\n", n);
    }
    return REAL_COUNT(s, n, c);
}
#else
typedef ptrdiff_t Py_ssize_t;
#define STRINGLIB_CHAR Element
#define STRINGLIB(x) x
#include "oracle.h"

size_t ZIG_COUNT(const Element *, size_t, Element);

int
main(void)
{
    long page = sysconf(_SC_PAGESIZE);
    if (page <= 0) {
        return 2;
    }
    size_t count = 4 * (size_t)page / sizeof(Element);
    Element *p = mmap(NULL, 5 * page, PROT_READ | PROT_WRITE,
                       MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED || mprotect(p + count, page, PROT_NONE)) {
        return 2;
    }
    for (size_t i = 0; i < count; i++) {
        p[i] = (Element)((i % 31) * STEP);
    }
    for (size_t n = 0; n <= count; n++) {
        const Element *s = p + count - n;
        Element needle = (Element)((n % 31) * STEP);
        size_t expected = count_char_no_maxcount(s, n, needle);
        if (expected != ZIG_COUNT(s, n, needle)) {
            fprintf(stderr, "count mismatch at length %zu\n", n);
            return 1;
        }
    }
    printf("Checked %zu lengths up to the guard page\n", count + 1);
    return munmap(p, 5 * page) != 0;
}
#endif
