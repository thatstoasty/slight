from std import pathlib, time, benchmark
from std.benchmark import Bench, BenchConfig, Bencher, BenchId, BenchMetric, ThroughputMeasure
from std.python import Python, PythonObject
from std.sys import argv
from std.pathlib import Path

from slight import Connection
from slight.flags import PrepFlag
from slight.vtab.csvtab import load_module

from functions.bench_execute import bench_connect_overhead, bench_execute_single_insert, bench_execute_batch
from functions.bench_statement import bench_prepare, bench_bind_positional, bench_bind_named, bench_reset_and_rebind
from functions.bench_query import bench_query_raw_rows, bench_query_mapped, bench_query_typed_reflection, bench_one_row
from functions.bench_transaction import bench_transaction_commit, bench_transaction_rollback, bench_savepoint_nested
from functions.bench_functions import bench_udf_registration, bench_scalar_udf, bench_aggregate_udf, bench_window_udf

comptime BenchResults = Dict[String, Float64]

def _benchmark_selected(name: String) raises -> Bool:
    var args = argv()
    var regime = String("extended")
    var group = String("")
    var i = 0
    while i < len(args):
        if args[i] == "--regime" and i + 1 < len(args):
            regime = String(args[i + 1])
            i += 1
        elif args[i] == "--group" and i + 1 < len(args):
            group = String(args[i + 1])
            i += 1
        i += 1

    if regime == "extended":
        return True
    if regime == "core":
        return (
            name == "connect_overhead"
            or name == "execute_single_insert"
            or name == "execute_batch"
            or name == "statement_prepare"
            or name == "statement_bind_positional"
            or name == "query_raw_rows"
            or name == "transaction_commit"
        )
    if regime != "hot-path" or group == "":
        return False

    if group == "connection":
        return name == "connect_overhead"
    if group == "execute":
        return name == "execute_single_insert" or name == "execute_batch"
    if group == "statement":
        return (
            name == "statement_prepare"
            or name == "statement_bind_positional"
            or name == "statement_bind_named"
            or name == "statement_reset_and_rebind"
        )
    if group == "query":
        return (
            name == "query_raw_rows"
            or name == "query_mapped"
            or name == "query_typed_reflection"
            or name == "query_one_row"
        )
    if group == "transaction":
        return (
            name == "transaction_commit"
            or name == "transaction_rollback"
            or name == "savepoint_nested"
        )
    if group == "functions":
        return (
            name == "udf_registration"
            or name == "scalar_udf"
            or name == "aggregate_udf"
            or name == "window_udf"
        )
    if group == "vtab":
        return (
            name == "csvtab_full_scan"
            or name == "csvtab_count"
            or name == "csvtab_filter"
            or name == "csvtab_connect"
        )
    return False



def _validate_cli_args() raises:
    var args = argv()
    var regime = String("extended")
    var group = String("")
    # argv() includes the script path at index 0 when invoked by Mojo.
    # Begin parsing at the first user-supplied argument.
    var i = 1

    while i < len(args):
        if args[i] == "--regime":
            if i + 1 >= len(args):
                raise Error("--regime requires a value")
            regime = String(args[i + 1])
            i += 1
        elif args[i] == "--group":
            if i + 1 >= len(args):
                raise Error("--group requires a value")
            group = String(args[i + 1])
            i += 1
        elif args[i] == "--print-relative" or args[i] == "--overwrite" or args[i] == "--validate-only":
            pass
        else:
            raise Error(t"Unknown benchmark argument: {args[i]}")
        i += 1

    if regime != "core" and regime != "hot-path" and regime != "extended":
        raise Error(t"Unknown benchmark regime: {regime}")

    if regime == "hot-path":
        if group == "":
            raise Error("--regime hot-path requires --group")
        if (
            group != "connection"
            and group != "execute"
            and group != "statement"
            and group != "query"
            and group != "transaction"
            and group != "functions"
            and group != "vtab"
        ):
            raise Error(t"Unknown hot-path group: {group}")
    elif group != "":
        raise Error("--group is only valid with --regime hot-path")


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
    var io = Python.import_module("io")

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
            var diff_str = String(sign + String(diff_pct)[byte=0:5] + "%")
            var speedup_str = String(String(speedup)[byte=0:4] + "x")
            var old_str = String(String(old_val)[byte=0:6])
            var new_str = String(String(new_val)[byte=0:6])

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
    var header = String("Run on unknown system")
    try:
        var platform = Python.import_module("platform")
        var system = String(platform.system())

        var cpu_info = String("")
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


def _bytes_measure(n_bytes: Int) raises -> ThroughputMeasure:
    return ThroughputMeasure(BenchMetric.bytes, n_bytes)


def main() raises:
    _validate_cli_args()
    var args = argv()
    for i in range(len(args)):
        if args[i] == "--validate-only":
            print("Benchmark CLI arguments are valid.")
            return

    # Use multiple independent repetitions so min/mean/max describe a sample
    # distribution rather than collapsing to one identical measurement.
    var config = BenchConfig(num_repetitions=5)
    config.verbose_timing = True
    config.flush_denormals = True
    config.show_progress = True
    var bench = Bench(config^)

    if _benchmark_selected("csvtab_full_scan"):
        var csv_path = String(pathlib._dir_of_current_file()) + "/data/bench.csv"
        var file_bytes: Int
        with open(csv_path, "r") as f:
            file_bytes = f.read().byte_length()
        
        with Connection.open_in_memory() as conn:
            load_module(conn)
            conn.execute_batch(
                t"CREATE VIRTUAL TABLE t USING csv(filename='{csv_path}', header=yes)"
            )

            
            def csvtab_full_scan_bench(mut b: Bencher) raises {mut conn}:
                @always_inline
                def do() raises {mut conn}:
                    var stmt = conn.prepare("SELECT id, name, value, category FROM t", PrepFlag.NONE)
                    for _ in stmt.query():
                        pass
                b.iter(do)

            def csvtab_count_bench(mut b: Bencher) raises {mut conn}:
                @always_inline
                def do() raises {mut conn}:
                    var stmt = conn.prepare("SELECT COUNT(*) FROM t", PrepFlag.NONE)
                    for _ in stmt.query():
                        pass
                b.iter(do)

            def csvtab_filter_bench(mut b: Bencher) raises {mut conn}:
                @always_inline
                def do() raises {mut conn}:
                    var stmt = conn.prepare(
                        "SELECT id, name FROM t WHERE CAST(value AS INTEGER) > 498", PrepFlag.NONE
                    )
                    for _ in stmt.query():
                        pass
                b.iter(do)

            def csvtab_connect_bench(mut b: Bencher) raises {mut conn, imm csv_path}:
                @always_inline
                def do() raises {mut conn, imm csv_path}:
                    conn.execute_batch(
                        t"""CREATE VIRTUAL TABLE t2 USING csv(filename='{csv_path}', header=yes);
                        DROP TABLE IF EXISTS t2;"""
                    )
                b.iter(do)

            if _benchmark_selected("csvtab_full_scan"):
                bench.bench_function(csvtab_full_scan_bench, BenchId("csvtab_full_scan"))
            if _benchmark_selected("csvtab_count"):
                bench.bench_function(csvtab_count_bench, BenchId("csvtab_count"))
            if _benchmark_selected("csvtab_filter"):
                bench.bench_function(csvtab_filter_bench, BenchId("csvtab_filter"))
            if _benchmark_selected("csvtab_connect"):
                bench.bench_function(csvtab_connect_bench, BenchId("csvtab_connect"))

    if _benchmark_selected("connect_overhead") or _benchmark_selected("execute_single_insert"):
        # execute / execute_batch
        with Connection.open_in_memory() as conn:
            conn.execute_batch("CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT, value REAL)")
            if _benchmark_selected("connect_overhead"):
                bench.bench_function(bench_connect_overhead, BenchId("connect_overhead"))
            def execute_single_insert_bench(mut b: Bencher) raises {mut conn}:
                bench_execute_single_insert(b, conn)
            def execute_batch_bench(mut b: Bencher) raises {mut conn}:
                bench_execute_batch(b, conn)
            if _benchmark_selected("execute_single_insert"):
                bench.bench_function(execute_single_insert_bench, BenchId("execute_single_insert"))
            if _benchmark_selected("execute_batch"):
                bench.bench_function(execute_batch_bench, BenchId("execute_batch"))

    if _benchmark_selected("statement_prepare"):
        # prepare / bind / reset
        with Connection.open_in_memory() as conn:
            conn.execute_batch("CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT, value REAL)")
            def statement_prepare_bench(mut b: Bencher) raises {mut conn}:
                bench_prepare(b, conn)
            def statement_bind_positional_bench(mut b: Bencher) raises {mut conn}:
                bench_bind_positional(b, conn)
            def statement_bind_named_bench(mut b: Bencher) raises {mut conn}:
                bench_bind_named(b, conn)
            def statement_reset_and_rebind_bench(mut b: Bencher) raises {mut conn}:
                bench_reset_and_rebind(b, conn)
            if _benchmark_selected("statement_prepare"):
                bench.bench_function(statement_prepare_bench, BenchId("statement_prepare"))
            if _benchmark_selected("statement_bind_positional"):
                bench.bench_function(statement_bind_positional_bench, BenchId("statement_bind_positional"))
            if _benchmark_selected("statement_bind_named"):
                bench.bench_function(statement_bind_named_bench, BenchId("statement_bind_named"))
            if _benchmark_selected("statement_reset_and_rebind"):
                bench.bench_function(statement_reset_and_rebind_bench, BenchId("statement_reset_and_rebind"))

    if _benchmark_selected("query_raw_rows"):
        # row iteration / mapping
        with Connection.open_in_memory() as conn:
            conn.execute_batch("CREATE TABLE t (id INTEGER, name TEXT, value REAL)")
            comptime sql = _build_insert_iteration_bench_data_sql[200]()
            conn.execute_batch(sql)
            def query_raw_rows_bench(mut b: Bencher) raises {mut conn}:
                bench_query_raw_rows(b, conn)
            def query_mapped_bench(mut b: Bencher) raises {mut conn}:
                bench_query_mapped(b, conn)
            def query_typed_reflection_bench(mut b: Bencher) raises {mut conn}:
                bench_query_typed_reflection(b, conn)
            def query_one_row_bench(mut b: Bencher) raises {mut conn}:
                bench_one_row(b, conn)
            if _benchmark_selected("query_raw_rows"):
                bench.bench_function(query_raw_rows_bench, BenchId("query_raw_rows"))
            if _benchmark_selected("query_mapped"):
                bench.bench_function(query_mapped_bench, BenchId("query_mapped"))
            if _benchmark_selected("query_typed_reflection"):
                bench.bench_function(query_typed_reflection_bench, BenchId("query_typed_reflection"))
            if _benchmark_selected("query_one_row"):
                bench.bench_function(query_one_row_bench, BenchId("query_one_row"))

    if _benchmark_selected("transaction_commit"):
        # transactions / savepoints
        with Connection.open_in_memory() as conn:
            conn.execute_batch("CREATE TABLE t (id INTEGER PRIMARY KEY)")
            def transaction_commit_bench(mut b: Bencher) raises {mut conn}:
                bench_transaction_commit(b, conn)
            def transaction_rollback_bench(mut b: Bencher) raises {mut conn}:
                bench_transaction_rollback(b, conn)
            def savepoint_nested_bench(mut b: Bencher) raises {mut conn}:
                bench_savepoint_nested(b, conn)
            if _benchmark_selected("transaction_commit"):
                bench.bench_function(transaction_commit_bench, BenchId("transaction_commit"))
            if _benchmark_selected("transaction_rollback"):
                bench.bench_function(transaction_rollback_bench, BenchId("transaction_rollback"))
            if _benchmark_selected("savepoint_nested"):
                bench.bench_function(savepoint_nested_bench, BenchId("savepoint_nested"))

    if _benchmark_selected("udf_registration"):
        # scalar / aggregate / window functions
        with Connection.open_in_memory() as conn:
            comptime sql = _build_insert_function_bench_data_sql[200]()
            conn.execute_batch("CREATE TABLE t (value INTEGER)")
            conn.execute_batch(sql)
            if _benchmark_selected("udf_registration"):
                bench.bench_function(bench_udf_registration, BenchId("udf_registration"))
            def scalar_udf_bench(mut b: Bencher) raises {mut conn}:
                bench_scalar_udf(b, conn)
            def aggregate_udf_bench(mut b: Bencher) raises {mut conn}:
                bench_aggregate_udf(b, conn)
            def window_udf_bench(mut b: Bencher) raises {mut conn}:
                bench_window_udf(b, conn)
            if _benchmark_selected("scalar_udf"):
                bench.bench_function(scalar_udf_bench, BenchId("scalar_udf"))
            if _benchmark_selected("aggregate_udf"):
                bench.bench_function(aggregate_udf_bench, BenchId("aggregate_udf"))
            if _benchmark_selected("window_udf"):
                bench.bench_function(window_udf_bench, BenchId("window_udf"))

    run_benchmarks(bench)
