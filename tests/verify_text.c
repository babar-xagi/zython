/* Exercise the parser and GC interfaces through the actual pinned headers. */
#include <Python.h>
#include "pycore_object_stack.h"
#include "pycore_pyarena.h"
#include "pycore_token.h"
#include "tokenizer/source.h"
#include <assert.h>
#include <stdarg.h>
#include <stdint.h>

static int format(char *out, size_t n, const char *fmt, ...)
{
    va_list args;
    va_start(args, fmt);
    int result = PyOS_vsnprintf(out, n, fmt, args);
    va_end(args);
    return result;
}

int main(int argc, char **argv)
{
    PyConfig cfg;
    PyConfig_InitPythonConfig(&cfg);
    PyStatus status = PyConfig_SetBytesArgv(&cfg, argc, argv);
    assert(!PyStatus_Exception(status));
    status = Py_InitializeFromConfig(&cfg);
    PyConfig_Clear(&cfg);
    assert(!PyStatus_Exception(status));
    char out[16];
    assert(format(out, sizeof(out), "%d %.2f %s", 42, 1.25, "a") == 9);
    assert(strcmp(out, "42 1.25 a") == 0 && out[15] == 0);

    _PyTok_SourceText src;
    _PyTok_SourceInit(&src);
    assert(_PyTok_SourceAppendLine(&src, "one\n", 4) == 0);
    assert(_PyTok_SourceAppendLineWithNewline(&src, "two", 3) == 4);
    Py_ssize_t n;
    const char *line = _PyTok_SourceLineView(&src, 2, &n);
    assert(n == 3 && memcmp(line, "two", 3) == 0);
    assert(_PyTok_SourceAppendLine(&src, "a\nb", 3) == -1);
    assert(PyErr_ExceptionMatches(PyExc_SystemError));
    PyErr_Clear();
    _PyTok_SourceDiscard(&src);
    assert(_PyTok_SourceAppendLineWithNewline(&src, "", 0) == 8);
    _PyTok_SourceClear(&src);

    PyArena *arena = _PyArena_New();
    assert(arena);
    for (size_t i = 0; i < 17000; i += 39) {
        void *buf = _PyArena_Malloc(arena, i);
        assert(buf && (uintptr_t)buf % 8 == 0);
        memset(buf, 42, i);
    }
    PyObject *list = PyList_New(0);
    assert(list);
    assert(_PyArena_AddPyObject(arena, Py_NewRef(list)) == 0);
    assert(Py_REFCNT(list) == 2);
    _PyArena_Free(arena);
    assert(Py_REFCNT(list) == 1);

    _PyObjectStack a = {0}, b = {0};
    assert(_PyObjectStack_Push(&a, list) == 0);
    for (int i = 0; i < 1000; i++) {
        assert(_PyObjectStack_Push(&b, Py_None) == 0);
    }
    _PyObjectStack_Merge(&a, &b);
    assert(!b.head);
    for (int i = 0; i < 1000; i++) {
        assert(_PyObjectStack_Pop(&a) == Py_None);
    }
    assert(_PyObjectStack_Pop(&a) == list);
    _PyObjectStack_Clear(&a);
    assert(!a.head);
    Py_DECREF(list);
    for (int i = 0; i <= N_TOKENS; i++) puts(_PyParser_TokenNames[i]);
    for (int i = -1; i < 256; i++) {
        putchar(_PyToken_OneChar(i));
        for (int j = -1; j < 256; j++) {
            putchar(_PyToken_TwoChars(i,j,0));
            putchar(_PyToken_TwoChars(i,j,1));
            for (int k = 0; k < 128; k++) putchar(_PyToken_ThreeChars(i,j,k));
        }
    }
    return Py_FinalizeEx() < 0;
}
