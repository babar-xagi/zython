/* Keep configuration-dependent CPython macros in the configured C build. */
#include "Python.h"
#include "pycore_freelist.h"
#include "pycore_pystate.h"
#include "pycore_object_stack.h"
#include "../Parser/tokenizer/source.h"
#include <stddef.h>

#ifdef Py_DEBUG
#  error "The text batch targets the non-debug GIL build"
#endif
_Static_assert(BUFSIZ == 8192 && sizeof(_PyTok_SourceText) == 40, "tokenizer ABI");
_Static_assert(offsetof(_PyTok_SourceText, nlines) == 32, "source offsets");
_Static_assert(sizeof(_PyObjectStackChunk) == 2048 && offsetof(_PyObjectStackChunk, n) == 8, "stack ABI");

_PyObjectStackChunk *zython_stack_pop(void)
{
    return _Py_FREELIST_POP_MEM(object_stack_chunks);
}

void zython_stack_release(_PyObjectStackChunk *buf)
{
    _Py_FREELIST_FREE(object_stack_chunks, buf, PyMem_RawFree);
}

int zython_sep(PyObject *obj)
{
    if (PyUnicode_Check(obj)) {
        return PyUnicode_KIND(obj) == PyUnicode_1BYTE_KIND
            ? (int)PyUnicode_READ_CHAR(obj, 0) : -1;
    }
    return PyBytes_Check(obj) ? (unsigned char)PyBytes_AS_STRING(obj)[0] : -2;
}

unsigned char *zython_unicode_data(PyObject *obj)
{
    return PyUnicode_1BYTE_DATA(obj);
}

/* Keep the address of the field, not a cached element array. */
PyObject ***zython_list_storage(PyObject *items)
{
    return &((PyListObject *)items)->ob_item;
}

const char *zython_item_utf8(PyObject *item, Py_ssize_t *len)
{
    if (PyUnicode_IS_ASCII(item)) {
        *len = PyUnicode_GET_LENGTH(item);
        return (const char *)PyUnicode_1BYTE_DATA(item);
    }
    return PyUnicode_AsUTF8AndSize(item, len);
}
