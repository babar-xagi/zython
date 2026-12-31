/* Check the private symbols against the configured headers and a real link. */
#include <Python.h>
#include "pycore_getopt.h"
#include <assert.h>
#include <wchar.h>

extern int PyFPE_counter;
extern double PyFPE_dummy(void *);
extern unsigned short _Py_get_387controlword(void);
extern void _Py_set_387controlword(unsigned short);

int main(void)
{
    assert(PyFPE_counter == 0 && PyFPE_dummy(NULL) == 1.0);
    unsigned short saved = _Py_get_387controlword();
    _Py_set_387controlword(saved ^ 0x400);
    unsigned short changed = _Py_get_387controlword();
    _Py_set_387controlword(saved);
    assert(changed == (saved ^ 0x400) && _Py_get_387controlword() == saved);

    struct _PyOS_GetOpt state;
    wchar_t *argv[] = {L"python", L"-BScpass", L"--", L"file", NULL};
    _PyOS_GetOpt_Init(&state, 4, argv);
    assert(_PyOS_GetOpt(&state) == 'B' && state.index == 2);
    assert(_PyOS_GetOpt(&state) == 'S');
    assert(_PyOS_GetOpt(&state) == 'c' && state.arg == argv[1] + 4);
    assert(_PyOS_GetOpt(&state) == -1 && state.index == 3);
    assert(Py_GetVersion() == Py_GetVersion());
    assert(Py_Version == PY_VERSION_HEX);
    assert(PyOS_mystricmp("abc", "ABC") == 0);
    assert(PyOS_strtol("-0x1f", NULL, 0) == -31);
    return 0;
}
