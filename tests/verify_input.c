/* Exercise the actual interpreter ABI, including memo mask collisions. */
#include <Python.h>
#include "pegen.h"
#include "lexer/state.h"
#include "tokenizer/reader_internal.h"
#include <assert.h>

static void
check_memo(void)
{
    Token token = {0};
    Token *table[] = {&token};
    Parser p = {.arena = _PyArena_New(), .fill = 1, .size = 1, .tokens = table};
    assert(p.arena);
    Memo *direct = _PyPegen_insert_memo_direct(&p, 0, 11);
    assert(direct && direct == token.memo && !direct->node);
    assert(token.memo_mask == (1ULL << 11));
    p.mark = 1;
    assert(!_PyPegen_insert_memo(&p, 0, 75, &token));
    assert(token.memo->next == direct && token.memo_mask == (1ULL << 11));
    assert(!_PyPegen_update_memo(&p, 0, 11, &p));
    assert(direct->mark == 1 && direct->node == &p && token.memo->next == direct);
    assert(!_PyPegen_update_memo(&p, 0, 63, NULL));
    assert(token.memo_mask == ((1ULL << 11) | (1ULL << 63)));
    for (int i = 0; i < 16384; ++i) {
        assert(!_PyPegen_insert_memo(&p, 0, 1000 + i, &token));
    }
    assert(token.memo_mask == UINT64_MAX);
    void *node = NULL;
    p.mark = 0;
    assert(_PyPegen_is_memoized(&p, 11, &node) && node == &p && p.mark == 1);
    _PyArena_Free(p.arena);
}

static void
check_decoder(void)
{
    struct tok_state *t = _PyTokenizer_FromString("pass", 1, 0);
    assert(t);
    Py_ssize_t n;
    char *s = _PyTok_NormalizeNewlines("a\r\nb\rc\n", 7, &n);
    assert(s && n == 6 && !memcmp(s, "a\nb\nc\n", 7));
    PyMem_Free(s);
    assert(!_PyTok_CopyBytes("", -1) && PyErr_ExceptionMatches(PyExc_MemoryError));
    PyErr_Clear();
    assert(!_PyTok_NormalizeNewlines("", PY_SSIZE_T_MAX, &n));
    assert(PyErr_ExceptionMatches(PyExc_MemoryError));
    PyErr_Clear();
    _PyTok_Chunk a = {.data = "#!\n", .len = 3};
    _PyTok_Chunk b = {.data = "# coding: iso_latin_1\n", .len = 22};
    assert(_PyTok_DetectEncoding(t, &a, NULL, 0, &n) == _PYTOK_ENCODING_NEED_SECOND_LINE);
    assert(_PyTok_DetectEncoding(t, &a, &b, 1, &n) == _PYTOK_ENCODING_DONE);
    assert(!n && !strcmp(t->reader->encoding, "iso-8859-1"));
    _PyTok_Chunk data = {.data = "\xe9", .len = 1, .implicit_newline = 1};
    assert(!_PyTok_DecodeOnce(t, &data, "latin-1", NULL));
    assert(data.ownership == _PYTOK_CHUNK_PYOBJECT && data.implicit_newline);
    assert(data.len == 2 && !memcmp(data.data, "\xc3\xa9", 2));
    _PyTok_ChunkClear(&data);
    assert(!data.owner && !data.data && !data.len);
    _PyTokenizer_Free(t);
}

// NAME shares its mask bit with rule 65. A collision must build the node,
// while a real hit must reuse it and restore its saved parser position.
static void
check_names(void)
{
    Token token = {.type = NAME, .lineno = 1, .end_lineno = 1, .end_col_offset = 5};
    Token *table[] = {&token};
    Parser p = {.arena = _PyArena_New(), .fill = 1, .size = 1, .tokens = table};
    token.bytes = PyBytes_FromString("value");
    assert(token.bytes && p.arena);
    assert(!_PyPegen_insert_memo(&p, 0, NAME + 64, &token));
    expr_ty node = _PyPegen_name_token(&p);
    assert(node && node->kind == Name_kind && node->end_col_offset == 5);
    assert(PyUnicode_CompareWithASCIIString(node->v.Name.id, "value") == 0);
    assert(p.mark == 1 && token.memo->type == NAME);
    p.mark = 0;
    assert(_PyPegen_name_token(&p) == node && p.mark == 1);
    p.mark = 0;
    assert(!_PyPegen_update_memo(&p, 0, NAME, NULL));
    assert(!_PyPegen_name_token(&p) && p.mark == 0 && !p.error_indicator);
    PyMem_Free(p.identifier_cache);
    _PyArena_Free(p.arena);
    Py_DECREF(token.bytes);
}

int main(int argc, char **argv)
{
    PyConfig cfg;
    PyConfig_InitPythonConfig(&cfg);
    assert(!PyStatus_Exception(PyConfig_SetBytesArgv(&cfg, argc, argv)));
    assert(!PyStatus_Exception(Py_InitializeFromConfig(&cfg)));
    PyConfig_Clear(&cfg);
    check_memo();
    check_names();
    check_decoder();
    assert(!PyErr_Occurred());
    return Py_FinalizeEx() < 0;
}
