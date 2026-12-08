/*
 * A minimal SQLite extension that adds `greet(name)`, used by main.mojo.
 *
 * Build it with `pixi run build` from this directory. That compiles it into build/ with the C compiler
 * and sqlite3ext.h from this project's pixi environment.
 */
#include <sqlite3ext.h>
SQLITE_EXTENSION_INIT1

static void greet(sqlite3_context *ctx, int argc, sqlite3_value **argv) {
    (void)argc;
    const unsigned char *name = sqlite3_value_text(argv[0]);
    if (name == 0) {
        sqlite3_result_null(ctx);
        return;
    }
    char *msg = sqlite3_mprintf("Hello, %s!", name);
    if (msg == 0) {
        sqlite3_result_error_nomem(ctx);
        return;
    }
    sqlite3_result_text(ctx, msg, -1, sqlite3_free);
}

/*
 * SQLite derives the default entry point from the file name: "greet.dylib" -> sqlite3_greet_init.
 */
#ifdef _WIN32
__declspec(dllexport)
#endif
int sqlite3_greet_init(sqlite3 *db, char **pzErrMsg, const sqlite3_api_routines *pApi) {
    (void)pzErrMsg;
    SQLITE_EXTENSION_INIT2(pApi);
    return sqlite3_create_function(db, "greet", 1, SQLITE_UTF8 | SQLITE_DETERMINISTIC | SQLITE_INNOCUOUS, 0, greet, 0, 0);
}
