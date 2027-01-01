/* Call internal ABI boundaries from the pinned C declarations. */
#include <Python.h>
#include "pegen.h"
#include "lexer/state.h"
#include <assert.h>

static void check_memo(PyArena *arena)
{
    Token tok = {.type = NAME};
    Token *tokens[] = {&tok};
    Parser p = {.arena = arena, .tokens = tokens, .fill = 1};
    void *value = &p;
    assert(!_PyPegen_is_memoized(&p, 7, &value) && value == &p);
    p.mark = 1;
    assert(_PyPegen_insert_memo(&p, 0, 7, &tok) == 0);
    p.mark = 0;
    assert(_PyPegen_insert_memo(&p, 0, 71, NULL) == 0);
    assert(!_PyPegen_is_memoized(&p, 135, &value) && p.mark == 0);
    assert(_PyPegen_is_memoized(&p, 71, &value) == 1 && !value && !p.mark);
    assert(_PyPegen_is_memoized(&p, 7, &value) == 1 && value == &tok && p.mark == 1);
    p.mark = 0;
    assert(!_PyPegen_expect_token(&p, NUMBER) && !p.mark);
    assert(_PyPegen_expect_token(&p, NAME) == &tok && p.mark == 1);
}

static void check_sequences(PyArena *arena)
{
    for (int n = 0; n < 128; n++) {
        asdl_generic_seq *g = _Py_asdl_generic_seq_new(n, arena);
        asdl_identifier_seq *s = _Py_asdl_identifier_seq_new(n, arena);
        asdl_int_seq *i = _Py_asdl_int_seq_new(n, arena);
        assert(g && s && i && g->size == n && s->size == n && i->size == n);
        for (int j = 0; j < n; j++) {
            assert(!g->elements[j] && !s->elements[j] && !i->typed_elements[j]);
            i->typed_elements[j] = j;
        }
    }
    assert(!_Py_asdl_generic_seq_new(-1, arena) && PyErr_ExceptionMatches(PyExc_MemoryError));
    PyErr_Clear();
    assert(!_Py_asdl_int_seq_new(PY_SSIZE_T_MAX, arena) && PyErr_ExceptionMatches(PyExc_MemoryError));
    PyErr_Clear();
}

static void check_tokens(void)
{
    struct tok_state *t = _PyTokenizer_FromString("(42) # text\n", 1, 0);
    struct token item;
    _PyToken_Init(&item);
    assert(t && item.type == -1 && item.span.start == -1 && !item.metadata);
    PyObject *x = PyList_New(0), *y = PyList_New(0);
    assert(x && y);
    _PyTokenizer_SetContext(t, x, y);
    _PyTokenizer_SetContext(t, y, x);
    assert(Py_REFCNT(x) == 2 && Py_REFCNT(y) == 2);
    _PyTokenizer_SetOptions(t, 0, 1);
    _PyTokenizer_Get(t, &item);
    _PyTokenizer_Info info = _PyTokenizer_GetInfo(t);
    assert(info.filename == y && info.module == x && info.level == 1);
    assert(info.delimiter == '(' && info.delimiter_loc.byte_col == 0);
    assert(_PyTokenizer_HasTrailingStatement(t));
    _PyTokenizer_Get(t, &item);
    _PyToken_View v;
    _PyToken_GetView(t, &item, &v);
    assert(v.length == 2 && memcmp(v.text, "42", 2) == 0);
    _PyTokenizer_Get(t, &item);
    assert(!_PyTokenizer_HasTrailingStatement(t));
    _PyToken_Free(&item);
    _PyTokenizer_Free(t);
    assert(Py_REFCNT(x) == 1 && Py_REFCNT(y) == 1);
    Py_DECREF(x);
    Py_DECREF(y);
}

int main(int argc, char **argv)
{
    PyConfig cfg;
    PyConfig_InitPythonConfig(&cfg);
    assert(!PyStatus_Exception(PyConfig_SetBytesArgv(&cfg, argc, argv)));
    assert(!PyStatus_Exception(Py_InitializeFromConfig(&cfg)));
    PyConfig_Clear(&cfg);
    PyArena *arena = _PyArena_New();
    assert(arena);
    check_sequences(arena);
    check_memo(arena);
    check_tokens();
    _PyArena_Free(arena);
    assert(!PyErr_Occurred());
    return Py_FinalizeEx() < 0;
}
