"""Raw SQLite statment wrapper."""
from slight.enums import DataType, StatementIsExplain, TextEncoding
from slight.error import SqliteError, decode_error
from slight.result import SqliteResult
from slight.sqlite3.api import SqliteLibrary
from slight.sqlite3.result import sqlite3_errcode
from slight.sqlite3.statement import (
    sqlite3_bind_blob64,
    sqlite3_bind_double,
    sqlite3_bind_int64,
    sqlite3_bind_null,
    sqlite3_bind_parameter_count,
    sqlite3_bind_parameter_index,
    sqlite3_bind_parameter_name,
    sqlite3_bind_pointer,
    sqlite3_bind_text64,
    sqlite3_clear_bindings,
    sqlite3_column_blob,
    sqlite3_column_bytes,
    sqlite3_column_count,
    sqlite3_column_database_name,
    sqlite3_column_decltype,
    sqlite3_column_double,
    sqlite3_column_int64,
    sqlite3_column_name,
    sqlite3_column_origin_name,
    sqlite3_column_table_name,
    sqlite3_column_text,
    sqlite3_column_type,
    sqlite3_db_handle,
    sqlite3_expanded_sql,
    sqlite3_finalize,
    sqlite3_reset,
    sqlite3_sql,
    sqlite3_step,
    sqlite3_stmt,
    sqlite3_stmt_isexplain,
    sqlite3_stmt_readonly,
    sqlite3_stmt_status,
)
from slight.sqlite3.types import FunctionUnavailableError, MutExternalPointer
from slight.sqlite3.value import ResultDestructorFn
from slight.sqlite_buffer import SqliteMallocString
from slight.trace import StatementStatus
from slight.util import _c_char_ptr_to_string_span, _ptr_to_sqlite_malloc_string
from std.ffi import CStringSpan, c_char, c_int


struct RawStatement(
    not Deinitable else "RawStatement must be explicitly destroyed. Use self.finalize() to destroy.", Movable
):
    """A raw SQL statement wrapper around a pointer to a `sqlite3_stmt`."""

    var stmt: MutExternalPointer[sqlite3_stmt]
    """A pointer to the `sqlite3_stmt` that represents this statement."""
    var _lib: SqliteLibrary
    """The loaded library, kept so that stepping and reading columns skip the global lookup."""
    var generation: UInt64
    """Counts every `step()` and `reset()`.

    Each one invalidates the memory behind the current row's values, so a `Row`
    saves this when it is created and checks it is unchanged before reading.
    """

    def __init__(out self, stmt: MutExternalPointer[sqlite3_stmt]):
        """Wraps a prepared statement.

        Args:
            stmt: The prepared statement to take ownership of.
        """
        self.stmt = stmt
        self._lib = SqliteLibrary.load()
        self.generation = 0

    def unsafe_ptr[
        origin: Origin, address_space: AddressSpace, //
    ](ref[origin, address_space] self) -> Pointer[sqlite3_stmt, origin, address_space=address_space]:
        """Retrieves a pointer to the underlying memory.

        Parameters:
            origin: The origin of the `RawStatement`.
            address_space: The `AddressSpace` of the `RawStatement`.

        Returns:
            The pointer to the underlying memory.
        """
        return (
            self.stmt.unsafe_mut_cast[origin.mut]()
            .unsafe_origin_cast[origin]()
            .unsafe_address_space_cast[address_space]()
        )

    def column_int64(self, idx: UInt) -> Int64:
        """Returns the value of the specified column as a 64-bit integer.

        Args:
            idx: The index of the column to retrieve.

        Returns:
            The value of the specified column as a 64-bit integer.
        """
        return sqlite3_column_int64(self.unsafe_ptr(), c_int(idx), lib=self._lib)

    def column_double(self, idx: UInt) -> Float64:
        """Returns the value of the specified column as a double-precision float.

        Args:
            idx: The index of the column to retrieve.

        Returns:
            The value of the specified column as a Float64.
        """
        return sqlite3_column_double(self.unsafe_ptr(), c_int(idx), lib=self._lib)

    def _column_data_error(self, idx: UInt) -> SqliteError:
        """Returns the error for a column whose text or blob data SQLite did not return.

        SQLite returns no data for a NULL column, and for a TEXT or BLOB column
        only when it runs out of memory, recording `SQLITE_NOMEM` on the
        connection. If the connection holds no error code, assume that.

        Args:
            idx: The index of the column that could not be read.

        Returns:
            A `SQLITE_MISMATCH` error for a NULL column, otherwise the connection's current error.
        """
        if DataType(self.column_type(idx)) == DataType.null:
            return SqliteError(SqliteResult.MISMATCH, String(t"column {idx} is NULL"))

        guard case .some(db) = sqlite3_db_handle(self.stmt) else:
            return SqliteError(SqliteResult.NO_MEM, None)
        var code = SqliteResult(sqlite3_errcode(db))
        if code == SqliteResult.OK:
            code = SqliteResult.NO_MEM
        return decode_error(db, code)

    def _unsafe_column_text(self, idx: UInt) raises SqliteError -> StringSpan[origin_of(self)]:
        """Returns the value of the specified column as a borrowed text string.

        **Unsafe: the returned span borrows memory owned by SQLite.** SQLite
        invalidates the underlying pointer on the *next* `step()`, `reset()` or
        `finalize()` of this statement, and also when a different type accessor
        is called for the same column (which may convert the value in place).
        Reading the span after any of those is a use-after-free.

        The returned origin is the statement's, because the true bound — "until
        the next step" — is not expressible today, and Mojo does not currently
        enforce borrow exclusivity. **The compiler will not catch misuse here.**
        Copy the value (or use `Row.get[String]()`) before advancing the
        statement.

        Args:
            idx: The index of the column to retrieve.

        Returns:
            The value of the specified column as a StringSpan borrowing SQLite memory.

        Raises:
            SqliteError: `SQLITE_MISMATCH` if the column is NULL, or the connection's error
                (normally `SQLITE_NOMEM`) if SQLite could not produce the text.
        """
        guard case .some(text) = sqlite3_column_text(self.unsafe_ptr(), c_int(idx), lib=self._lib) else:
            raise self._column_data_error(idx)

        # Size by `sqlite3_column_bytes` (called after `sqlite3_column_text`), not `strlen`, so NUL bytes are kept.
        var n = sqlite3_column_bytes(self.unsafe_ptr(), c_int(idx), lib=self._lib)
        return StringSpan(
            unsafe_from_utf8=Span(
                unsafe_ptr=text.unsafe_bitcast[Byte]().unsafe_origin_cast[origin_of(self)](), length=Int(max(n, 0))
            )
        )

    def _unsafe_column_blob(self, idx: UInt) raises SqliteError -> Span[Byte, origin_of(self)]:
        """Returns the value of the specified column as borrowed binary data.

        **Unsafe: the returned span borrows memory owned by SQLite.** See
        `_unsafe_column_text` for the full invalidation rules — the same ones
        apply here. Copy the bytes before advancing the statement.

        Args:
            idx: The index of the column to retrieve.

        Returns:
            The value of the specified column as a Span of bytes borrowing SQLite memory.

        Raises:
            SqliteError: `SQLITE_MISMATCH` if the column is NULL, the connection's error
                (normally `SQLITE_NOMEM`) if SQLite could not produce the bytes, or
                `SQLITE_INTERNAL` if SQLite reports a negative length.
        """
        guard case .some(ptr) = sqlite3_column_blob(self.unsafe_ptr(), c_int(idx), lib=self._lib) else:
            # SQLite returns a NULL pointer for any zero-length value (an empty BLOB, or empty
            # TEXT read as bytes). Otherwise the column is NULL or SQLite ran out of memory.
            if (
                DataType(self.column_type(idx)) != DataType.null
                and sqlite3_column_bytes(self.unsafe_ptr(), c_int(idx), lib=self._lib) == 0
            ):
                return Span[Byte, origin_of(self)]()
            raise self._column_data_error(idx)

        var length = sqlite3_column_bytes(self.unsafe_ptr(), c_int(idx), lib=self._lib)
        if length < 0:
            raise SqliteError(SqliteResult.INTERNAL, String(t"column {idx} has a negative length: {length}"))

        # Widest bound we can express: the statement. The real bound is "until
        # the next step/reset/finalize or type conversion on this column".
        return Span(unsafe_ptr=ptr.unsafe_bitcast[Byte]().unsafe_origin_cast[origin_of(self)](), length=Int(length))

    def column_type(self, idx: UInt) -> Int32:
        """Returns the data type of the specified column.

        Args:
            idx: The index of the column to retrieve the type for.

        Returns:
            The SQLite data type constant for the column.
        """
        return sqlite3_column_type(self.unsafe_ptr(), c_int(idx), lib=self._lib)

    def column_count(self) -> Int32:
        """Returns the number of columns in the result set.

        Returns:
            The number of columns returned by the prepared statement.
        """
        return sqlite3_column_count(self.unsafe_ptr(), lib=self._lib)

    def bind_parameter_index(self, mut name: String) -> Optional[UInt]:
        """Returns the index of the parameter with the given name.

        Args:
            name: The name of the parameter (e.g., ":param", "@param", "$param").

        Returns:
            The 1-based index of the parameter, or 0 if not found.
        """
        var result = sqlite3_bind_parameter_index(self.unsafe_ptr(), name.as_c_string_span().ptr(), lib=self._lib)
        if result == 0:
            return None

        return UInt(result)

    def bind_parameter_count(self) -> Int32:
        """Returns the number of parameters in the prepared statement.

        Returns:
            The number of SQL parameters (?, ?NNN, :VVV, @VVV, $VVV) in the statement.
        """
        return sqlite3_bind_parameter_count(self.unsafe_ptr(), lib=self._lib)

    def bind_null(mut self, index: UInt) -> SqliteResult:
        """Binds a NULL value to the specified parameter.

        Args:
            index: The 1-based index of the parameter to bind.

        Returns:
            The SQLite result code from binding the NULL value.
        """
        return sqlite3_bind_null(self.unsafe_ptr(), Int32(index), lib=self._lib)

    def bind_int64(mut self, index: UInt, value: Int64) -> SqliteResult:
        """Binds a 64-bit integer value to the specified parameter.

        Args:
            index: The 1-based index of the parameter to bind.
            value: The integer value to bind.

        Returns:
            The SQLite result code from binding the integer value.
        """
        return sqlite3_bind_int64(self.unsafe_ptr(), Int32(index), value, lib=self._lib)

    def bind_double(mut self, index: UInt, value: Float64) -> SqliteResult:
        """Binds a double-precision float value to the specified parameter.

        Args:
            index: The 1-based index of the parameter to bind.
            value: The float value to bind.

        Returns:
            The SQLite result code from binding the float value.
        """
        return sqlite3_bind_double(self.unsafe_ptr(), Int32(index), value, lib=self._lib)

    def bind_text[
        origin: ImmOrigin, //
    ](mut self, index: UInt, value: StringSpan[origin], destructor_callback: ResultDestructorFn) -> SqliteResult:
        """Binds a text string value to the specified parameter.

        The text is borrowed, not copied: SQLite is given a pointer and an
        explicit byte count, so `value` need not be NUL-terminated. Whether
        SQLite takes its own copy is decided by `destructor_callback`
        (`SQLITE_TRANSIENT` copies; `SQLITE_STATIC` does not and requires the
        caller to keep the buffer alive).

        Parameters:
            origin: The origin of the borrowed text.

        Args:
            index: The 1-based index of the parameter to bind.
            value: The string value to bind. Need not be NUL-terminated.
            destructor_callback: The destructor function to call when SQLite is done with the text.

        Returns:
            The SQLite result code from binding the text value.
        """
        return sqlite3_bind_text64(
            self.unsafe_ptr(),
            c_int(index),
            value.unsafe_ptr().unsafe_bitcast[c_char](),
            UInt64(len(value.as_bytes())),
            TextEncoding.utf8.code(),
            destructor_callback,
            lib=self._lib,
        )

    def bind_blob(
        mut self, index: UInt, value: ImmSpan[Byte, _], destructor_callback: ResultDestructorFn
    ) -> SqliteResult:
        """Binds a blob value to the specified parameter.

        Args:
            index: The 1-based index of the parameter to bind.
            value: The blob value to bind.
            destructor_callback: The destructor function to call when SQLite is done with the blob.

        Returns:
            The SQLite result code from binding the blob value.
        """
        return sqlite3_bind_blob64(
            self.unsafe_ptr(),
            c_int(index),
            value.unsafe_ptr().unsafe_bitcast[NoneType](),
            UInt64(len(value)),
            destructor_callback,
            lib=self._lib,
        )

    def bind_pointer(
        mut self,
        index: UInt,
        value: MutExternalPointer[NoneType],
        type_name: CStringSpan[ImmStaticOrigin],
        destructor_callback: ResultDestructorFn,
    ) raises FunctionUnavailableError -> SqliteResult:
        """Binds an application pointer to the specified parameter (`sqlite3_bind_pointer`).

        SQL sees the parameter as NULL; only code that asks `sqlite3_value_pointer` for the
        same `type_name` gets the pointer back.

        Args:
            index: The 1-based index of the parameter to bind.
            value: The pointer.
            type_name: The pointer's type tag. Must be a string literal; SQLite keeps it.
            destructor_callback: Called by SQLite to release `value` when it is done with it.
                It is called even if binding fails.

        Returns:
            The SQLite result code from binding the pointer.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_bind_pointer`.
        """
        return sqlite3_bind_pointer(self.unsafe_ptr(), c_int(index), value, type_name.ptr(), destructor_callback)

    def sql(self) -> Optional[StringSpan[origin_of(self)]]:
        """Returns the original SQL text of the prepared statement.

        Returns:
            The original SQL statement used to prepare this statement.
        """
        # We don't really know the origin of this string, it's a pointer returned by SQLite.
        # But it should be valid as long as the statement is valid, so we use the same origin as the statement.
        guard case .some(sql) = sqlite3_sql(self.unsafe_ptr()) else:
            return None
        return StringSpan(unsafe_from_utf8=CStringSpan(unsafe_from_ptr=sql.unsafe_origin_cast[origin_of(self)]()))

    def expanded_sql(self) -> Optional[SqliteMallocString]:
        """Returns the SQL text of the prepared statement with bound parameters expanded.

        Returns:
            The SQL statement with parameter values substituted, or None if SQLite could not
            allocate it or it would exceed `SQLITE_LIMIT_LENGTH`.
        """
        # We don't really know the origin of this string, it's a pointer returned by SQLite.
        # But it should be valid as long as the statement is valid, so we use the same origin as the statement.
        return sqlite3_expanded_sql(self.unsafe_ptr()).map(_ptr_to_sqlite_malloc_string)

    def finalize(deinit self) -> SqliteResult:
        """Destroys the prepared statement and releases its resources.

        After calling this method, the statement should not be used again.

        Returns:
            The SQLite result code from finalizing the statement.
        """
        return sqlite3_finalize(self.unsafe_ptr(), lib=self._lib)

    def step(mut self) -> SqliteResult:
        """Executes the prepared statement and advances to the next result row.

        Returns:
            SQLITE_ROW if a new row is available, SQLITE_DONE if execution is complete,
            or another SQLite result code.
        """
        self.generation += 1
        return sqlite3_step(self.unsafe_ptr(), lib=self._lib)

    def reset(mut self) -> SqliteResult:
        """Resets the prepared statement back to its initial state.

        This allows the statement to be re-executed with the same or different
        bound parameter values.

        Returns:
            The SQLite result code.
        """
        self.generation += 1
        return sqlite3_reset(self.unsafe_ptr(), lib=self._lib)

    def clear_bindings(mut self) -> SqliteResult:
        """Clears all bound parameter values from the prepared statement.

        This allows the statement to be re-executed with new parameter values.

        Returns:
            The SQLite result code.
        """
        return sqlite3_clear_bindings(self.unsafe_ptr(), lib=self._lib)

    def parameter_name(mut self, index: UInt) -> Optional[CStringSpan[ImmUntrackedOrigin]]:
        """Returns the name of a parameter, including its prefix (e.g. `:id`).

        Args:
            index: The 1-based parameter index.

        Returns:
            The name, or None for a nameless `?` parameter or an index out of range.
        """
        return sqlite3_bind_parameter_name(self.unsafe_ptr(), c_int(index)).map(_c_char_ptr_to_string_span)

    def column_decltype(
        mut self, idx: UInt
    ) raises FunctionUnavailableError -> Optional[CStringSpan[ImmUntrackedOrigin]]:
        """Returns the declared type of a result column, from its table's `CREATE TABLE`.

        Args:
            idx: The column index.

        Returns:
            The declared type, or None for an expression or an index out of range.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 does not provide `sqlite3_column_decltype`.
        """
        return sqlite3_column_decltype(self.unsafe_ptr(), c_int(idx)).map(_c_char_ptr_to_string_span)

    def column_source(
        mut self, idx: UInt
    ) raises FunctionUnavailableError -> Optional[
        Tuple[CStringSpan[ImmUntrackedOrigin], CStringSpan[ImmUntrackedOrigin], CStringSpan[ImmUntrackedOrigin]]
    ]:
        """Returns the database, table, and column a result column is read from.

        Args:
            idx: The column index.

        Returns:
            The database, table, and column names, or None for an expression or an index out of range.

        Raises:
            FunctionUnavailableError: If libsqlite3 was built without `SQLITE_ENABLE_COLUMN_METADATA`.
        """
        var stmt = self.unsafe_ptr()
        var db = sqlite3_column_database_name(stmt, c_int(idx))
        var table = sqlite3_column_table_name(stmt, c_int(idx))
        var column = sqlite3_column_origin_name(stmt, c_int(idx))
        if not db or not table or not column:
            return None

        return (
            CStringSpan(unsafe_from_ptr=db.value()),
            CStringSpan(unsafe_from_ptr=table.value()),
            CStringSpan(unsafe_from_ptr=column.value()),
        )

    def column_name(self, idx: UInt) -> Optional[CStringSpan[ImmUntrackedOrigin]]:
        """Returns the name of the specified column.

        Args:
            idx: The index of the column.

        Returns:
            The name of the column as a CStr, or None if the index is out of bounds.
        """
        var i = c_int(idx)
        if i < 0 or i >= self.column_count():
            return None

        # Null ptr indicates an OOM, which we treat as None here.
        return sqlite3_column_name(self.unsafe_ptr(), i, lib=self._lib).map(_c_char_ptr_to_string_span)

    def is_explain(self) raises FunctionUnavailableError -> StatementIsExplain:
        """Returns whether the prepared statement is an EXPLAIN statement.

        Returns:
            * StatementIsExplain.other if it is an ordinary statement or a NULL pointer.
            * StatementIsExplain.explain if the prepared statement is an EXPLAIN statement.
            * StatementIsExplain.explain_query_plan if the statement is an EXPLAIN QUERY PLAN.

        Raises:
            FunctionUnavailableError: If the loaded libsqlite3 is missing a C function this needs.
        """
        var state = sqlite3_stmt_isexplain(self.unsafe_ptr())
        if state == 0:
            return .other
        elif state == 1:
            return .explain
        else:
            # TODO: sqlite should return only 2 here, not going to try handling the case
            # where sqlite returns an invalid value, for now.
            return .explain_query_plan

    def is_read_only(self) -> Bool:
        """Returns whether the prepared statement is read-only.

        A read-only statement is one that does not modify the database (e.g., a SELECT statement).

        Returns:
            True if the statement is read-only, False otherwise.
        """
        return sqlite3_stmt_readonly(self.unsafe_ptr()) != 0

    def get_status(self, status: StatementStatus, *, reset: Bool) -> Int32:
        """Returns the current value of a status counter for this statement.

        Args:
            status: Which counter to read.
            reset: If True, the counter is reset to zero after reading.

        Returns:
            The current value of the requested counter.
        """
        return sqlite3_stmt_status(self.unsafe_ptr(), status.value, c_int(1 if reset else 0))
