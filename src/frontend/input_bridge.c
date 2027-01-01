/* Private layouts and macro-only interfaces for the pinned Linux GIL build. */
#include "Python.h"
#include "pycore_runtime.h"
#include "pegen.h"

#define OFFSET(T, field, off) _Static_assert(offsetof(T, field) == off, #T "." #field)
OFFSET(Parser, tok, 0);
OFFSET(Parser, tokens, 8);
OFFSET(Parser, mark, 16);
OFFSET(Parser, arena, 32);
OFFSET(Parser, error_indicator, 96);
OFFSET(Parser, feature_version, 104);
OFFSET(Parser, known_err_token, 136);
OFFSET(Parser, call_invalid_rules, 148);
OFFSET(Parser, identifier_cache, 176);
OFFSET(Token, type, 0);
OFFSET(Token, bytes, 8);
OFFSET(Token, is_incomplete, 21);
OFFSET(Token, lineno, 24);
OFFSET(Token, col_offset, 28);
OFFSET(Token, end_lineno, 32);
OFFSET(Token, end_col_offset, 36);
OFFSET(Token, memo, 40);
OFFSET(Token, memo_mask, 48);
OFFSET(Memo, type, 0);
OFFSET(Memo, mark, 4);
OFFSET(Memo, node, 8);
OFFSET(Memo, next, 16);
_Static_assert(sizeof(Memo) == 24, "Memo size");

PyObject *zython_decoder_call(PyObject *decoder, PyObject *input, int final)
{
    return PyObject_CallMethodObjArgs(decoder, &_Py_ID(decode), input,
                                      final ? Py_True : Py_False, NULL);
}

PyObject *zython_decoder_state(PyObject *decoder)
{
    return PyObject_CallMethodNoArgs(decoder, &_Py_ID(getstate));
}

int zython_input_matches(PyObject *owner, char *data)
{
    return PyBytes_Check(owner) && data == PyBytes_AS_STRING(owner);
}

int zython_state_pending(PyObject *state)
{
    if (!PyTuple_Check(state) || PyTuple_GET_SIZE(state) != 2 ||
        !PyBytes_Check(PyTuple_GET_ITEM(state, 0)) ||
        !PyLong_Check(PyTuple_GET_ITEM(state, 1))) {
        return -1;
    }
    return PyBytes_GET_SIZE(PyTuple_GET_ITEM(state, 0)) != 0;
}

const char *zython_non_unicode_type(PyObject *obj)
{
    return PyUnicode_Check(obj) ? NULL : Py_TYPE(obj)->tp_name;
}

int zython_set_filename(PyObject *exc, PyObject *filename)
{
    return PyObject_SetAttr(exc, &_Py_ID(filename), filename);
}
