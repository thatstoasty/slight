from functions.bench_csvtab import (
    CSVTabBenchContext,
    bench_csvtab_count,
    bench_csvtab_create_and_drop,
    bench_csvtab_filter,
    bench_csvtab_full_scan,
)
from functions.bench_execute import bench_connect_overhead, bench_execute_batch, bench_execute_single_insert
from functions.bench_functions import (
    bench_aggregate_udf,
    bench_scalar_udf,
    bench_typed_aggregate_udf,
    bench_typed_scalar_udf,
    bench_typed_window_udf,
    bench_udf_registration,
    bench_window_udf,
)
from functions.bench_query import bench_one_row, bench_query_mapped, bench_query_raw_rows, bench_query_typed_reflection
from functions.bench_statement import (
    bench_bind_named,
    bench_bind_positional,
    bench_bind_positional_cached,
    bench_prepare,
    bench_prepare_cached,
    bench_reset_and_rebind,
)
from functions.bench_transaction import bench_savepoint_nested, bench_transaction_commit, bench_transaction_rollback
from slight.sqlite3.types import MutExternalPointer
from slight.vtab.csvtab import load_module
from std import benchmark, pathlib
from std.benchmark import Bench, BenchConfig, Bencher, BenchId, BenchMetric, ThroughputMeasure
from std.python import Python
from std.sys import argv

from slight import Connection


comptime BenchResults = Dict[String, Float64]


def _truncate(s: String, n: Int) -> String:
    """Returns at most the first `n` bytes of `s`, which may be shorter than `n`."""
    return String(s[byte = 0 : min(n, s.byte_length())])

def run_benchmarks(mut m: Bench) raises:
    var args = argv()
    var print_relative = False
    var overwrite = False

    for i in range(len(args)):
        if args[i] == "--print-relative":
            print_relative = True
        if args[i] == "--overwrite":
            overwrite = True

    var report_str: String
    if print_relative or overwrite:
        report_str = capture_report(m)
        print(report_str)
    else:
        m.dump_report()
        return

    var new_results = parse_report(report_str)

    if print_relative:
        var old_content: String = ""
        try:
            with open("bench_result.txt", "r") as f:
                old_content = f.read()
        except:
            print("Could not read bench_result.txt for comparison")
        var old_results = parse_report(old_content)
        print_relative_performance(old_results^, new_results^)

    if overwrite:
        write_report(report_str)


def capture_report(mut m: Bench) raises -> String:
    var os = Python.import_module("os")
    var sys_py = Python.import_module("sys")

    # Create pipe
    var r_w = os.pipe()  # Returns (r, w) tuple
    var r = r_w[0]
    var w = r_w[1]

    var stdout_fd = sys_py.stdout.fileno()
    var saved_stdout = os.dup(stdout_fd)

    # Redirect stdout to pipe
    _ = os.dup2(w, stdout_fd)

    m.dump_report()

    # Flush and restore
    _ = sys_py.stdout.flush()
    _ = os.dup2(saved_stdout, stdout_fd)
    _ = os.close(w)

    # Read from pipe
    var file_obj = os.fdopen(r)
    var content = file_obj.read()

    return String(content)


def parse_report(report: String) raises -> BenchResults:
    var lines = report.split("\n")
    var results = BenchResults()

    # Find header index
    var header_idx = -1
    var col_idx = -1
    for i in range(len(lines)):
        if "mean (ms)" in lines[i]:
            header_idx = i
            var parts = lines[i].split("|")
            for j in range(len(parts)):
                if "mean (ms)" in parts[j]:
                    col_idx = j
            break

    if header_idx == -1 or col_idx == -1:
        return results^

    for i in range(header_idx + 1, len(lines)):
        var line = lines[i]
        if not line or line.strip().startswith("-"):
            continue
        var parts = line.split("|")
        if len(parts) > col_idx:
            var name = parts[1].strip()
            var val_str = parts[col_idx].strip()
            try:
                # Try direct Float64 parsing from string
                var val_flt = Float64(val_str)
                results[String(name)] = val_flt
            except:
                pass

    return results^


def print_relative_performance(
    var old_results: BenchResults,
    var new_results: BenchResults,
) raises:
    print("")
    print("Relative Performance (mean ms vs bench_result.txt)")
    print(
        "---------------------------------------------------------------------------------------------------------"
    )
    print(
        "| Benchmark Name                                | Old (ms)   | New"
        " (ms)   | Diff       | Speedup     |"
    )
    print(
        "|-----------------------------------------------|------------|------------|------------|-------------|"
    )

    for item in new_results.items():
        var name = item.key
        var new_val = item.value

        var name_pad = name
        while name_pad.byte_length() < 45:
            name_pad = name_pad + " "

        if name in old_results:
            var old_val = old_results[name]
            # Lower mean execution time is better, so a positive diff_pct
            # (new is slower than old) is a regression, not an improvement.
            var diff_pct = (new_val - old_val) / old_val * 100.0
            var speedup = old_val / new_val

            var sign = "+" if diff_pct >= 0 else ""
            var diff_str = sign + _truncate(String(diff_pct), 5) + "%"
            var speedup_str = _truncate(String(speedup), 4) + "x"
            var old_str = _truncate(String(old_val), 6)
            var new_str = _truncate(String(new_val), 6)

            # Pad output manually (inefficient but works without formatting lib)
            var pad_len = 10
            while old_str.byte_length() < pad_len:
                old_str = old_str + " "
            while new_str.byte_length() < pad_len:
                new_str = new_str + " "
            while diff_str.byte_length() < pad_len:
                diff_str = diff_str + " "
            while speedup_str.byte_length() < 11:
                speedup_str = speedup_str + " "

            # Color the diff/speedup columns. Apply after padding so the visual
            # column widths stay aligned (ANSI escapes are zero-width).
            # Threshold: ±1% to avoid coloring obvious noise. Since lower ms
            # is better, a slowdown (diff_pct > 1%) is colored red and a
            # speedup (diff_pct < -1%) is colored green -- the opposite of a
            # throughput metric where higher is better.
            comptime ANSI_GREEN = "\x1b[32m"
            comptime ANSI_RED = "\x1b[31m"
            comptime ANSI_RESET = "\x1b[0m"
            if diff_pct < -1.0:
                diff_str = ANSI_GREEN + diff_str + ANSI_RESET
                speedup_str = ANSI_GREEN + speedup_str + ANSI_RESET
            elif diff_pct > 1.0:
                diff_str = ANSI_RED + diff_str + ANSI_RESET
                speedup_str = ANSI_RED + speedup_str + ANSI_RESET

            print(
                "| "
                + name_pad
                + " | "
                + old_str
                + " | "
                + new_str
                + " | "
                + diff_str
                + " | "
                + speedup_str
                + " |"
            )
        else:
            print(
                "| "
                + name_pad
                + " | N/A        | "
                + String(new_val)[byte=0:6]
                + "     | N/A        | N/A         |"
            )

    print(
        "---------------------------------------------------------------------------------------------------------"
    )
    print("")


def write_report(report: String) raises:
    var header = "Run on unknown system"
    try:
        var platform = Python.import_module("platform")
        var system = String(platform.system())

        var cpu_info = ""
        if system == "Darwin":
            var subprocess = Python.import_module("subprocess")
            # Try to get MacOS CPU brand string
            try:
                var cmd = Python.evaluate(
                    "['sysctl', '-n', 'machdep.cpu.brand_string']"
                )
                var res = subprocess.check_output(cmd).decode("utf-8").strip()
                cpu_info = String(res)

                var cmd_cores = Python.evaluate(
                    "['sysctl', '-n', 'hw.physicalcpu']"
                )
                var cores = (
                    subprocess.check_output(cmd_cores).decode("utf-8").strip()
                )

                var cmd_mem = Python.evaluate("['sysctl', '-n', 'hw.memsize']")
                var mem_bytes = (
                    subprocess.check_output(cmd_mem).decode("utf-8").strip()
                )
                # Use Python to format bytes to GB
                var mem_gb_py = Python.evaluate(
                    "'{:.2f}'.format(" + String(mem_bytes) + "/(1024**3))"
                )
                var mem_gb = String(mem_gb_py)

                cpu_info = (
                    cpu_info
                    + "\nCores: "
                    + String(cores)
                    + "\nMemory: "
                    + mem_gb
                    + " GB"
                )
            except:
                pass

        if cpu_info.byte_length() == 0:
            cpu_info = (
                String(platform.machine()) + " " + String(platform.processor())
            )

        header = (
            "Run on "
            + String(system)
            + " "
            + String(platform.release())
            + "\nCPU: "
            + cpu_info
        )
    except:
        pass

    var content = header + "\n\n" + report
    with open("bench_result.txt", "w") as f:
        f.write(content)
    print("Updated bench_result.txt")


def get_gbs_measure(input: String) raises -> ThroughputMeasure:
    return ThroughputMeasure(BenchMetric.bytes, input.byte_length())


def _build_insert_function_bench_data_sql[count: Int]() -> String:
    var sql = ""
    comptime for i in range(count):
        sql.write(t"INSERT INTO t (value) VALUES ({i});")
    return sql^


def _build_insert_iteration_bench_data_sql[count: Int]() -> String:
    var sql = ""
    comptime for i in range(count):
        sql.write(t"INSERT INTO t (id, name, value) VALUES ({i}, 'row', {i});")
    return sql^


def run[F: def(mut Bencher) raises -> None](mut m: Bench, func: F, name: String) raises:
    m.bench_function(func, BenchId(name))


def run[
    F: def(mut Bencher, MutExternalPointer[Connection]) raises -> None
](mut m: Bench, func: F, name: String, mut conn: Connection) raises:
    # Benchmarks get their input read-only, so they receive a pointer to mutate the connection through.
    m.bench_with_input(func, BenchId(name), MutPointer(to=conn).unsafe_origin_cast[MutUntrackedOrigin]())


def _bytes_measure(n_bytes: Int) raises -> ThroughputMeasure:
    return ThroughputMeasure(BenchMetric.bytes, n_bytes)


def run_with_context[
    F: def(mut Bencher, CSVTabBenchContext) raises -> None
](mut m: Bench, func: F, name: String, ctx: CSVTabBenchContext) raises:
    m.bench_with_input(func, BenchId(name), ctx, [_bytes_measure(ctx.file_bytes)])


def main() raises:
    var config = BenchConfig()
    config.verbose_timing = True
    config.flush_denormals = True
    config.show_progress = True
    var bench = Bench(config^)

    var csv_path = String(pathlib._dir_of_current_file()) + "/data/bench.csv"
    var file_bytes: Int
    with open(csv_path, "r") as f:
        file_bytes = f.read().byte_length()

    with Connection.open_in_memory() as conn:
        load_module(conn)
        conn.execute_batch(
            t"CREATE VIRTUAL TABLE t USING csv(filename='{csv_path}', header=yes)"
        )

        var csv_tab_context = CSVTabBenchContext(
            csv_path, file_bytes, MutPointer(to=conn).unsafe_origin_cast[MutUntrackedOrigin]()
        )
        run_with_context(bench, bench_csvtab_full_scan, "csvtab_full_scan", csv_tab_context)
        run_with_context(bench, bench_csvtab_count, "csvtab_count", csv_tab_context)
        run_with_context(bench, bench_csvtab_filter, "csvtab_filter", csv_tab_context)
        run_with_context(bench, bench_csvtab_create_and_drop, "csvtab_connect", csv_tab_context)

    # execute / execute_batch
    with Connection.open_in_memory() as conn:
        conn.execute_batch("CREATE TABLE t (id INTEGER, name TEXT, value REAL)")
        run(bench, bench_connect_overhead, "connect_overhead")
        run(bench, bench_execute_single_insert, "execute_single_insert", conn)
        run(bench, bench_execute_batch, "execute_batch", conn)

    # prepare / bind / reset
    with Connection.open_in_memory() as conn:
        conn.execute_batch("CREATE TABLE t (id INTEGER, name TEXT, value REAL)")
        run(bench, bench_prepare, "statement_prepare", conn)
        run(bench, bench_prepare_cached, "statement_prepare_cached", conn)
        run(bench, bench_bind_positional, "statement_bind_positional", conn)
        run(bench, bench_bind_positional_cached, "statement_bind_positional_cached", conn)
        run(bench, bench_bind_named, "statement_bind_named", conn)
        run(bench, bench_reset_and_rebind, "statement_reset_and_rebind", conn)

    # row iteration / mapping
    with Connection.open_in_memory() as conn:
        conn.execute_batch("CREATE TABLE t (id INTEGER, name TEXT, value REAL)")
        comptime sql = _build_insert_iteration_bench_data_sql[200]()
        conn.execute_batch(sql)
        run(bench, bench_query_raw_rows, "query_raw_rows", conn)
        run(bench, bench_query_mapped, "query_mapped", conn)
        run(bench, bench_query_typed_reflection, "query_typed_reflection", conn)
        run(bench, bench_one_row, "query_one_row", conn)

    # transactions / savepoints
    with Connection.open_in_memory() as conn:
        conn.execute_batch("CREATE TABLE t (id INTEGER)")
        run(bench, bench_transaction_commit, "transaction_commit", conn)
        run(bench, bench_transaction_rollback, "transaction_rollback", conn)
        run(bench, bench_savepoint_nested, "savepoint_nested", conn)

    # scalar / aggregate / window functions
    with Connection.open_in_memory() as conn:
        comptime sql = _build_insert_function_bench_data_sql[200]()
        conn.execute_batch("CREATE TABLE t (value INTEGER)")
        conn.execute_batch(sql)
        run(bench, bench_udf_registration, "udf_registration")
        run(bench, bench_scalar_udf, "scalar_udf", conn)
        run(bench, bench_typed_scalar_udf, "typed_scalar_udf", conn)
        run(bench, bench_aggregate_udf, "aggregate_udf", conn)
        run(bench, bench_window_udf, "window_udf", conn)
        run(bench, bench_typed_aggregate_udf, "typed_aggregate_udf", conn)
        run(bench, bench_typed_window_udf, "typed_window_udf", conn)

    run_benchmarks(bench)
