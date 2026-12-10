"""The 16-byte BLOB format `Int128` and `UInt128` are stored in.

SQLite's INTEGER is 64 bits, so `Int128` and `UInt128` always bind as a 16-byte BLOB, most
significant byte first. `Int128` flips its sign bit first, so `Int128.min` is all zero bytes, 0 is
`x'80'` followed by 15 zero bytes, and -1 is `x'7F'` followed by 15 `x'FF'` bytes. That's the
format of rusqlite's `i128_blob` feature, so either library reads what the other wrote.

SQLite compares BLOBs byte by byte, so `ORDER BY`, comparisons and indexes on such a column follow
numeric order.
"""

comptime INT128_SIGN_BIT = UInt128(1) << 127
"""The bit flipped in an `Int128` so its bytes sort in numeric order."""

comptime INT128_BLOB_SIZE = 16
"""The size in bytes of a stored `Int128` or `UInt128`."""


def to_be_bytes(bits: UInt128) -> List[Byte]:
    """Returns the 16 bytes of `bits`, most significant first.

    Args:
        bits: The value to encode.

    Returns:
        The bytes.
    """
    var bytes = List[Byte](capacity=INT128_BLOB_SIZE)
    for i in range(INT128_BLOB_SIZE):
        bytes.append(Byte((bits >> UInt128(8 * (INT128_BLOB_SIZE - 1 - i))) & 0xFF))
    return bytes^


def from_be_bytes(bytes: Span[Byte, _]) -> UInt128:
    """Decodes bytes written by `to_be_bytes`, most significant first.

    Args:
        bytes: The bytes; the caller checks there are 16.

    Returns:
        The decoded bits.
    """
    var bits = UInt128(0)
    for b in bytes:
        bits = (bits << 8) | UInt128(b)
    return bits
