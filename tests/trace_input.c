/* Link only into the probe. A mark is printed on the first call at each boundary. */
#include "Python.h"
#include "pegen.h"
#include "lexer/lexer_internal.h"
#include "tokenizer/helpers.h"

#define TRACE(type, name, params, args) \
    extern type __real_##name params; \
    type __wrap_##name params { \
        static int seen; \
        if (!seen) { seen = 1; puts(#name); } \
        return __real_##name args; \
    }

TRACE(int, _PyPegen_insert_memo, (Parser *p, int idx, int rule, void *node),
      (p, idx, rule, node))
TRACE(Memo *, _PyPegen_insert_memo_direct, (Parser *p, int idx, int rule),
      (p, idx, rule))
TRACE(expr_ty, zython_name_from_token, (Parser *p, Token *t), (p, t))
TRACE(int, _PyLexer_scan_string, (struct tok_state *t, struct token *tok, int q),
      (t, tok, q))
TRACE(PyObject *, _PyPegen_parse_string, (Parser *p, Token *tok), (p, tok))
TRACE(int, _PyTokenizer_ensure_utf8, (const char *line, struct tok_state *t, int row),
      (line, t, row))
TRACE(int, _PyTok_PrepareString,
      (struct tok_state *t, const char *s, int utf8, int exec, int crlf),
      (t, s, utf8, exec, crlf))
