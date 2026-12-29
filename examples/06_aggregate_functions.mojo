from slight.functions import Context, FunctionFlags

from slight import AggregateState, Connection, Row


struct Average(AggregateState):
    """The state of an aggregate function. Each group of rows gets a new one."""

    comptime Result = Optional[Float64]
    var sum: Float64
    var count: Int

    def __init__(out self):
        self.sum = 0
        self.count = 0

    def step(mut self, x: Float64):
        """Adds a row. Rows where `x` is NULL are skipped."""
        self.sum += x
        self.count += 1

    def finalize(self) -> Optional[Float64]:
        """Returns the result, which is NULL if there were no rows."""
        if self.count == 0:
            return None
        return self.sum / Float64(self.count)


# Functions that take a `Context` read the arguments themselves, and can use user data.
# TODO: Show what happens if an error is raised in one of the funcs.
def sum_init(mut ctx: Context) raises -> Int64:
    """Initialize the accumulator to 0."""
    return 0


def sum_step(mut ctx: Context, mut acc: Int64) raises:
    """Add the current row's first argument to the running sum."""
    acc += ctx.get_int64(0)


def sum_finalize(mut ctx: Context, acc: Int64) raises -> Int64:
    """Return the final accumulated sum."""
    return acc


def main() raises:
    var conn = Connection.open_in_memory()

    # Set up a test table with some integer values.
    conn.execute_batch(
        """
        CREATE TABLE numbers (value INTEGER);
        INSERT INTO numbers VALUES (1);
        INSERT INTO numbers VALUES (2);
        INSERT INTO numbers VALUES (3);
        INSERT INTO numbers VALUES (4);
        INSERT INTO numbers VALUES (5);
        """
    )

    # The number of arguments and their types come from `step`.
    conn.create_aggregate_function[Average.step]("average")
    print("Average:", conn.one_column[Float64]("SELECT average(value) FROM numbers"))  # Expected: Average: 3.0

    # Register the custom aggregate function.
    conn.create_aggregate_function[sum_init, sum_step, sum_finalize](
        "my_sum",
        n_arg=1,
        flags=FunctionFlags.utf8 | FunctionFlags.deterministic,
    )

    def get_result(row: Row) raises -> Int64:
        return row.get[Int64](0)

    var result = conn.one_row("SELECT my_sum(value) FROM numbers", get_result)
    print("Sum:", result)  # Expected: Sum: 15
