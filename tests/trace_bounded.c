/* Linux-only: link this with --wrap to test the C to Zig dispatch. */
#include <stdint.h>
#include <stdio.h>

#define CHECK(bits, type, needle)                                             \
extern size_t __real_zython_bounded_u##bits(const type *, size_t, type, size_t); \
size_t __wrap_zython_bounded_u##bits(const type *s, size_t n, type c, size_t k) \
{                                                                              \
    if (c == needle && k == 7) fprintf(stderr, "%d %zu\n", bits, n);            \
    return __real_zython_bounded_u##bits(s, n, c, k);                            \
}

CHECK(8, uint8_t, 'x')
CHECK(16, uint16_t, 0x4e2d)
CHECK(32, uint32_t, 0x1f40d)
