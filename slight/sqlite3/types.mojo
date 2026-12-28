"""Opaque pointer and callback typedefs matching SQLite3's C types."""
from std.ffi import CompilationTarget, c_char, c_int
from std.memory import MaybeUninit
from std.sys import size_of
from std.sys.defines import get_defined_string, is_defined
from std.utils import StaticTuple
from std.utils._nicheable import UnsafeSingleNicheable


comptime SQLITE_LINK_STATIC = is_defined["SQLITE_STATIC"]()
"""Whether libsqlite3 is linked into the binary instead of loaded at runtime.

Set with ``mojo build -D SQLITE_STATIC -Xlinker /path/to/libsqlite3.a``. Every C call is then
an ``external_call`` resolved by the linker, and ``sqlite()`` (the ``dlopen`` handle) is never
used. A function the archive was built without (such as the session extension) fails at link
time if called, rather than raising ``FunctionUnavailableError`` at runtime.

``mojo run`` cannot link an archive: under the JIT the symbols resolve against whatever
libsqlite3 is already loaded in the process, if any. Use ``mojo build`` with this flag.
"""


comptime SQLITE_EXTENSION_NAME: StaticString = get_defined_string["SQLITE_EXTENSION", ""]()
"""The name of the loadable extension being built, or `""` when not building one.

Set with ``mojo build --emit shared-lib -D SQLITE_EXTENSION=<name>``. Every C call then goes through the
function table SQLite passes to the extension's entry point, so libsqlite3 is never loaded. The name must
differ from that of every other slight extension loaded in the same process: each keeps its table under it.
"""


comptime ImmExternalPointer[type: AnyType] = ImmPointer[
    type, origin=ImmUntrackedOrigin, address_space=AddressSpace.generic, ...
]
"""Immable External Pointer. This points to data owned by SQLite and should not be modified by Mojo code.

Parameters:
    type: The type of the data the pointer points to.
"""
comptime MutExternalPointer[type: AnyType] = MutPointer[
    type, origin=MutUntrackedOrigin, address_space=AddressSpace.generic, ...
]
"""Mutable External Pointer. This points to data owned by SQLite and may be modified by Mojo code.

Parameters:
    type: The type of the data the pointer points to.
"""
comptime ImmExternalSpan[type: AnyType] = Span[type, origin=ImmUntrackedOrigin, ...]
"""Immable External Span. This points to data owned by SQLite and should not be modified by Mojo code.

Parameters:
    type: The type of the data the span points to.
"""
comptime MutExternalSpan[type: AnyType] = Span[type, origin=MutUntrackedOrigin, ...]
"""Mutable External Span. This points to data owned by SQLite and may be modified by Mojo code.

Parameters:
    type: The type of the data the span points to.
"""
comptime ImmExternalStringSpan = StringSpan[origin=ImmUntrackedOrigin]
"""Immable External StringSpan. This points to data owned by SQLite and should not be modified by Mojo code."""
comptime MutExternalStringSpan = StringSpan[origin=MutUntrackedOrigin]
"""Mutable External StringSpan. This points to data owned by SQLite and may be modified by Mojo code."""


# Typed NULL constants for optional C pointer arguments.
#
# `get_function[RetType]` infers each parameter's ABI from the argument passed at
# the call site, so a bare `None` literal is `NoneType` and does NOT lower to a
# null pointer — it silently corrupts the call. Always pass one of these instead
# of `None` for a nullable pointer slot.
comptime _NULL_C_STRING = Optional[ImmExternalPointer[c_char]](None)
"""NULL `const char *`."""
comptime _NULL_PTR = Optional[MutExternalPointer[NoneType]](None)
"""NULL `void *`. For a NULL callback, use an `Optional[CFunctionPointer[...]]`."""


struct CFunctionPointer[F: TrivialRegisterPassable](TrivialRegisterPassable, UnsafeSingleNicheable):
    """A C function pointer whose `Optional` is also one, with `None` as NULL.

    An `Optional` of a plain function type is wider than a C function pointer (16 bytes instead of 8), so it can't be a field of a C struct.
    Nor can it be a C argument: `None` can arrive as garbage. This tells `Optional` that a function's address is
    never 0, as `Pointer` does for its own. Unlike casting the function to a data pointer, it also works at compile
    time, where that cast silently gives NULL.

    Parameters:
        F: The callback's function type, a thin `abi("C")` function.
    """

    var function: Self.F
    """The function."""

    @implicit
    def __init__(out self, function: Self.F):
        """Wraps a C function.

        Args:
            function: The function.
        """
        comptime assert size_of[Self.F]() == size_of[Int](), "CFunctionPointer takes a C function pointer"
        self.function = function

    @staticmethod
    @doc_hidden
    def write_niche(memory: MutPointer[MaybeUninit[Self], _]):
        memory.unsafe_bitcast[type_of(_NULL_PTR)]().unsafe_write(None)

    @staticmethod
    @doc_hidden
    def isa_niche(memory: ImmPointer[MaybeUninit[Self], _]) -> Bool:
        return not memory.unsafe_bitcast[type_of(_NULL_PTR)]()[]


comptime _VARIADIC_ARGS_ON_STACK = CompilationTarget.is_apple_silicon()
"""Whether C passes variadic arguments on the stack instead of in registers.

`_DLCallable` can only make fixed-argument calls. On Linux (x86-64 and AArch64)
a variadic argument goes in the same register a fixed one in its position would,
so calling a variadic C function as if it took that many fixed arguments works.
Apple's ARM64 ABI instead passes every variadic argument on the stack. A call
there fills the eight argument registers (x0-x7) first, the fixed arguments then
`_VARIADIC_PAD` values, so the arguments after them land on the stack where
the callee looks for them.
"""
comptime _VARIADIC_PAD: Int64 = 0
"""Filler for an argument register the callee never reads (see `_VARIADIC_ARGS_ON_STACK`)."""


@fieldwise_init
struct FunctionUnavailableError(Copyable, Writable):
    """An optional SQLite C API function is missing from the loaded libsqlite3.

    Functions that are deprecated, depend on compile-time options, or are newer than the loaded
    SQLite version may be left out of the library.
    """

    var name: StaticString
    """The C function name, e.g. `"sqlite3_load_extension"`."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes a description of the error.

        Args:
            writer: The writer to write to.
        """
        writer.write(
            self.name,
            " is not available in the loaded libsqlite3: it was left out by the library's compile-time options",
            " or is newer than its SQLite version.",
        )


comptime SQLITE_UTF8: c_int = 1
"""SQLITE Text Encoding: UTF-8."""
comptime SQLITE_UTF16LE: c_int = 2
"""SQLITE Text Encoding: UTF-16 little-endian."""
comptime SQLITE_UTF16BE: c_int = 3
"""SQLITE Text Encoding: UTF-16 big-endian."""
comptime SQLITE_UTF16: c_int = 4
"""SQLITE Text Encoding: UTF-16 in the machine's native byte order."""
comptime SQLITE_ANY: c_int = 5
"""SQLITE Text Encoding: Any encoding (deprecated)."""
comptime SQLITE_UTF16_ALIGNED: c_int = 8
"""SQLITE Text Encoding: UTF-16 in native byte order with 2-byte aligned strings (sqlite3_create_collation only)."""

comptime SQLITE_WIN32_DATA_DIRECTORY_TYPE: c_int = 1
"""SQLITE Win32 Directory Type: sqlite3_win32_set_directory sets the data directory."""
comptime SQLITE_WIN32_TEMP_DIRECTORY_TYPE: c_int = 2
"""SQLITE Win32 Directory Type: sqlite3_win32_set_directory sets the temporary directory."""

comptime SQLITE_TXN_NONE: c_int = 0
"""SQLITE Transaction State: No transaction is pending."""
comptime SQLITE_TXN_READ: c_int = 1
"""SQLITE Transaction State: A read transaction is open: the database has been read but not written."""
comptime SQLITE_TXN_WRITE: c_int = 2
"""SQLITE Transaction State: A write transaction is open: the database has been written, or a write lock is held."""

comptime NOT_WITHIN: c_int = 0
"""R*Tree Query Result: The object is completely outside the query region."""
comptime PARTLY_WITHIN: c_int = 1
"""R*Tree Query Result: The object partially overlaps the query region."""
comptime FULLY_WITHIN: c_int = 2
"""R*Tree Query Result: The object is fully contained within the query region."""

comptime FTS5_TOKENIZE_QUERY: c_int = 1
"""FTS5 Tokenize Flag: The text being tokenized is a query."""
comptime FTS5_TOKENIZE_PREFIX: c_int = 2
"""FTS5 Tokenize Flag: The text being tokenized is a prefix query term."""
comptime FTS5_TOKENIZE_DOCUMENT: c_int = 4
"""FTS5 Tokenize Flag: The text being tokenized is a document being inserted or removed."""
comptime FTS5_TOKENIZE_AUX: c_int = 8
"""FTS5 Tokenize Flag: The text is being tokenized for an auxiliary function."""
comptime FTS5_TOKEN_COLOCATED: c_int = 1
"""FTS5 Token Flag: The token occupies the same position as the previous token (a synonym)."""


struct sqlite3_file(Movable):
    """OS Interface Open File Handle.

    An [sqlite3_file] object represents an open file in the
    [sqlite3_vfs | OS interface layer].  Individual OS interface
    implementations will
    want to subclass this object by appending additional fields
    for their own use.  The pMethods entry is a pointer to an
    [sqlite3_io_methods] object that defines methods for performing
    I/O operations on the open file.
    """

    pass


# ===----------------------------------------------------------------------=== #
# Callback Type Aliases
# ===----------------------------------------------------------------------=== #


struct sqlite3_snapshot(Movable):
    """Database Snapshot.

    An instance of the snapshot object records the state of a [WAL mode]
    database for some specific point in history.

    In [WAL mode], multiple [database connections] that are open on the
    same database file can each be reading a different historical version
    of the database file.  When a [database connection] begins a read
    transaction, that connection sees an unchanging copy of the database
    as it existed for the point in time when the transaction first started.
    Subsequent changes to the database from other connections are not seen
    by the reader until a new read transaction is started.

    The sqlite3_snapshot object records state information about an historical
    version of the database file so that it is possible to later open a new read
    transaction that sees that historical version of the database rather than
    the most recent version.
    """

    var hidden: StaticTuple[UInt8, 48]
    """Opaque data used internally by SQLite to represent the snapshot. The actual contents are not exposed."""
