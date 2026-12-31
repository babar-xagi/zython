/* Load into each interpreter so the linker resolves its actual C API. */
#include <Python.h>
#include <string.h>

unsigned long run_case(int id, unsigned long n)
{
    char a[4097], b[4097], *end;
    memset(a, 'a', sizeof(a)-1);
    memset(b, 'A', sizeof(b)-1);
    a[4096] = b[4096] = 0;
    unsigned long total = 0;
    for (unsigned long i = 0; i < n; i++) {
        switch (id) {
        case 0: total += PyOS_mystricmp("HeAdEr-X", "header-x"); break;
        case 1: total += PyOS_mystricmp(a, b); break;
        case 2: total += PyOS_mystrnicmp(a, b, 8); break;
        case 3: total += PyOS_mystrnicmp(a, b, 4096); break;
        case 4: total += PyOS_strtoul("12345678", &end, 10); break;
        case 5: total += PyOS_strtoul("0xfeedbeef", &end, 0); break;
        case 6: total += PyOS_strtol("-9223372036854775808", &end, 10); break;
        case 7: total += PyOS_strtoul("18446744073709551616", &end, 10); break;
        case 8: total += Py_GetVersion()[0]; break;
        case 9: total += Py_GetPlatform()[0] + Py_GetCompiler()[0] + Py_GetCopyright()[0]; break;
        }
    }
    return total;
}
