from slight import Connection, ImmExternalStringSlice, clear_config_log, config_log, log


def print_log(code: Int32, msg: ImmExternalStringSlice):
    # SQLite may call this from any thread that uses it, and it must not call back into SQLite.
    print("[sqlite log]", code, msg)


def main() raises:
    # The log callback is process-wide. Set it up before other threads start using SQLite.
    config_log(print_log)

    var conn = Connection.open_in_memory()

    # SQLite logs its own errors and warnings, such as a statement that fails to prepare.
    try:
        _ = conn.prepare("SELECT * FROM missing_table")
    except e:
        print("prepare failed:", e)

    # Applications can write to the same log. The message is logged as is, `%` included.
    var msg = String("cache warmed to 100%")
    log(Int32(0), msg)

    # Turn the log off again. Later messages go nowhere.
    clear_config_log()
    var dropped = String("not printed")
    log(Int32(0), dropped)
