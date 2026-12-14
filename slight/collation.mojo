"""Custom collating sequences.

This module provides the Mojo-facing callback type and C-ABI trampoline
used to bridge a user-defined Mojo comparison function to the SQLite
`sqlite3_create_collation_v2()` API.

The primary entry points are `Connection.create_collation()` and
`Connection.remove_collation()`.

See: https://www.sqlite.org/c3ref/create_collation.html
"""

from slight.error import SqliteError
from slight.ffi.types import (
    SQLITE_UTF8,
    CollationNeededCallbackFn,
    ImmExternalPointer,
    MutExternalPointer,
    sqlite3_connection,
)
from slight.result import SqliteResult
from std.ffi import CStringSpan, c_char, c_int

from slight.ffi import sqlite3


comptime CollationCompareFn = def(Span[Byte, ImmUntrackedOrigin], Span[Byte, ImmUntrackedOrigin]) thin -> Int
"""User-provided collation comparator type for `Connection.create_collation()`.

Given the raw bytes of two values being compared, returns an ordering
integer analogous to C's `strcmp`: negative if `left < right`, zero if
`left == right`, positive if `left > right`.
"""


def _collation_compare_callback(
    ctx: MutExternalPointer[NoneType],
    n_left: Int32,
    left: ImmExternalPointer[NoneType],
    n_right: Int32,
    right: ImmExternalPointer[NoneType],
) abi("C") -> c_int:
    """C-compatible callback for `sqlite3_create_collation_v2`.

    Reconstructs the user's `CollationCompareFn` from the `ctx` void pointer,
    builds byte spans over the two operands, and invokes it.

    Args:
        ctx: Void pointer whose address value IS the `CollationCompareFn` pointer.
        n_left: Length in bytes of the left operand.
        left: Pointer to the left operand's bytes.
        n_right: Length in bytes of the right operand.
        right: Pointer to the right operand's bytes.

    Returns:
        Negative if left < right, zero if equal, positive if left > right.
    """
    var fn_as_int = Int(ctx)
    var callback = Pointer(to=fn_as_int).unsafe_bitcast[CollationCompareFn]()[]
    var left_span = Span(unsafe_ptr=left.unsafe_bitcast[Byte](), length=Int(n_left))
    var right_span = Span(unsafe_ptr=right.unsafe_bitcast[Byte](), length=Int(n_right))
    return c_int(callback(left_span, right_span))


def _no_op_collation_destructor(pArg: Optional[MutExternalPointer[NoneType]]) abi("C"):
    """No-op destructor for `sqlite3_create_collation_v2`.

    Used when no heap-allocated user data was passed via `pArg` (the
    comparator function pointer is transmuted into the context value
    directly, so there is nothing to free).

    Args:
        pArg: The user data pointer (unused).
    """
    pass


struct CollationNeeded:
    """Passed to a `CollationNeededFn` when a statement uses a collation that isn't registered."""

    var _db: MutExternalPointer[sqlite3_connection]
    """The connection that needs the collation."""
    var name: String
    """The collation name the statement used."""

    def __init__(out self, db: MutExternalPointer[sqlite3_connection], var name: String):
        """Creates the request.

        Args:
            db: The connection.
            name: The collation name.
        """
        self._db = db
        self.name = name^

    def create_collation(mut self, compare: CollationCompareFn) raises SqliteError:
        """Registers `compare` under the requested name, like `Connection.create_collation`.

        Args:
            compare: The comparator.

        Raises:
            SqliteError: If SQLite rejects the registration.
        """
        var fn_val = compare
        var ctx = MutExternalPointer[NoneType](unsafe_from_address=Pointer(to=fn_val).unsafe_bitcast[Int]()[])
        var rc = sqlite3.sqlite3_create_collation_v2(
            self._db,
            self.name.as_c_string_span().ptr(),
            SQLITE_UTF8,
            ctx,
            _collation_compare_callback,
            _no_op_collation_destructor,
        )
        if rc != SqliteResult.OK:
            raise SqliteError(rc, String("could not create collation ", self.name))


comptime CollationNeededFn = def(mut CollationNeeded) thin raises -> None
"""Callback for `Connection.set_collation_needed()`.

Called the first time a statement uses an unknown collation; register it with
`CollationNeeded.create_collation`. If it isn't registered (or the callback raises),
preparing the statement fails with "no such collation sequence".
"""


def _collation_needed_callback(
    ctx: MutExternalPointer[NoneType],
    db: MutExternalPointer[sqlite3_connection],
    text_rep: c_int,
    name: ImmExternalPointer[c_char],
) abi("C"):
    """C-compatible callback for `sqlite3_collation_needed`.

    Args:
        ctx: Void pointer whose address value IS the `CollationNeededFn` pointer.
        db: The connection.
        text_rep: The text encoding SQLite would like (unused; collations are registered as UTF-8).
        name: The collation name.
    """
    var fn_as_int = Int(ctx)
    var callback = Pointer(to=fn_as_int).unsafe_bitcast[CollationNeededFn]()[]
    var request = CollationNeeded(db, String(CStringSpan(unsafe_from_ptr=name)))
    try:
        callback(request)
    except:
        # Errors can't cross into C; SQLite reports the collation as missing.
        pass


def _collation_needed_trampoline_ptr() -> MutExternalPointer[CollationNeededCallbackFn]:
    """Build a stable pointer to `_collation_needed_callback`.

    Returns:
        A pointer suitable for passing as the callback to `sqlite3_collation_needed`.
    """
    var fn_val: CollationNeededCallbackFn = _collation_needed_callback
    var addr = Pointer(to=fn_val).unsafe_bitcast[Int]()[]
    return MutExternalPointer[CollationNeededCallbackFn](unsafe_from_address=addr)
