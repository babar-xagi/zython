/* Benchmark-only interpreter. Avoid Python AST materialization and codegen. */
#include "Python.h"
#include "pycore_parser.h"
#include "pegen.h"
#include "pycore_pyarena.h"

unsigned long zython_events[5];

static PyObject *
parse(PyObject *self, PyObject *src)
{
    const char *bytes = PyBytes_AsString(src);
    if (!bytes) return NULL;
    PyArena *arena = _PyArena_New();
    if (!arena) return NULL;
    PyCompilerFlags flags = _PyCompilerFlags_INIT;
    struct _mod *tree = _PyParser_ASTFromString(bytes, Py_None, Py_file_input,
                                               &flags, arena, NULL, NULL);
    int ok = tree != NULL;
    _PyArena_Free(arena);
    if (!ok) return NULL;
    Py_RETURN_NONE;
}

static PyObject *
events(PyObject *self, PyObject *args)
{
    unsigned long *v = zython_events;
    PyObject *counts = Py_BuildValue("(kkkkk)", v[0], v[1], v[2], v[3], v[4]);
    memset(v, 0, sizeof(zython_events));
    return counts;
}

/* Isolate the public parser entry points from lexing and grammar cost.
   The tuple holds the token bytes alive for the entire arena lifetime. */
static PyObject *
names(PyObject *self, PyObject *items)
{
    if (!PyTuple_Check(items) || PyTuple_GET_SIZE(items) > 8192) {
        return PyErr_Format(PyExc_ValueError, "expected up to 8192 byte strings");
    }
    int count = (int)PyTuple_GET_SIZE(items);
    Token *tokens = PyMem_Calloc(count, sizeof *tokens);
    Token **table = PyMem_Malloc(count * sizeof *table);
    if (!tokens || !table) {
        PyMem_Free(tokens);
        PyMem_Free(table);
        return PyErr_NoMemory();
    }
    Parser p = {.arena = _PyArena_New(), .tokens = table, .fill = count, .size = count};
    PyObject *result = NULL;
    if (!p.arena) goto done;
    for (int i = 0; i < count; ++i) {
        tokens[i].type = NAME;
        tokens[i].bytes = PyTuple_GET_ITEM(items, i);
        if (!PyBytes_CheckExact(tokens[i].bytes)) {
            PyErr_SetString(PyExc_TypeError, "expected bytes");
            goto done;
        }
        table[i] = &tokens[i];
    }
    for (int i = 0; i < count; ++i) {
        if (!_PyPegen_name_token(&p)) goto done;
    }
    result = Py_NewRef(Py_None);
done:
    Py_XDECREF(p.normalize);
    PyMem_Free(p.identifier_cache);
    if (p.arena) _PyArena_Free(p.arena);
    PyMem_Free(table);
    PyMem_Free(tokens);
    return result;
}

static PyObject *
memo(PyObject *self, PyObject *args)
{
    Token tokens[512] = {0};
    Token *table[512];
    Parser p = {.arena = _PyArena_New(), .tokens = table, .fill = 512, .size = 512};
    if (!p.arena) return NULL;
    for (int i = 0; i < 512; ++i) {
        table[i] = &tokens[i];
        p.mark = i + 1;
        for (int j = 0; j < 16; ++j) {
            if (_PyPegen_insert_memo(&p, i, 1000 + j, table[i]) < 0) {
                _PyArena_Free(p.arena);
                return NULL;
            }
        }
    }
    _PyArena_Free(p.arena);
    Py_RETURN_NONE;
}

static PyMethodDef methods[] = {
    {"names", names, METH_O, NULL},
    {"memo", memo, METH_NOARGS, NULL},
    {"parse", parse, METH_O, NULL},
    {"events", events, METH_NOARGS, NULL},
    {NULL}
};
static struct PyModuleDef mod = {
    PyModuleDef_HEAD_INIT, "_parser_probe", NULL, -1, methods
};

static PyObject *init(void) { return PyModule_Create(&mod); }

int main(int argc, char **argv)
{
    if (PyImport_AppendInittab("_parser_probe", init) < 0) return 1;
    return Py_BytesMain(argc, argv);
}
