/* Link only into the verification executable. Record the real runtime calls. */
#include <Python.h>

extern int __real_zython_compact_nops(void *);
extern PyObject *__real_zython_token_result(int, PyObject *, Py_ssize_t,
                                            Py_ssize_t, Py_ssize_t,
                                            Py_ssize_t, PyObject *);

int __wrap_zython_compact_nops(void *block)
{
    static int seen;
    int n = __real_zython_compact_nops(block);
    if (n > 0 && !seen) {
        seen = 1;
        puts("nops");
    }
    return n;
}

PyObject *__wrap_zython_token_result(int type, PyObject *s, Py_ssize_t a,
                                     Py_ssize_t b, Py_ssize_t c, Py_ssize_t d,
                                     PyObject *line)
{
    static int seen;
    if (!seen) {
        seen = 1;
        puts("result");
    }
    return __real_zython_token_result(type, s, a, b, c, d, line);
}
