"""Device characteristics that a VFS reports for a file."""
from std.ffi import c_int


comptime SQLITE_IOCAP_ATOMIC: c_int = 1
"""SQLITE I/O Capability: All writes to the file are atomic."""
comptime SQLITE_IOCAP_ATOMIC512: c_int = 2
"""SQLITE I/O Capability: Aligned writes of 512 bytes are atomic."""
comptime SQLITE_IOCAP_ATOMIC1K: c_int = 4
"""SQLITE I/O Capability: Aligned writes of 1 KiB are atomic."""
comptime SQLITE_IOCAP_ATOMIC2K: c_int = 8
"""SQLITE I/O Capability: Aligned writes of 2 KiB are atomic."""
comptime SQLITE_IOCAP_ATOMIC4K: c_int = 16
"""SQLITE I/O Capability: Aligned writes of 4 KiB are atomic."""
comptime SQLITE_IOCAP_ATOMIC8K: c_int = 32
"""SQLITE I/O Capability: Aligned writes of 8 KiB are atomic."""
comptime SQLITE_IOCAP_ATOMIC16K: c_int = 64
"""SQLITE I/O Capability: Aligned writes of 16 KiB are atomic."""
comptime SQLITE_IOCAP_ATOMIC32K: c_int = 128
"""SQLITE I/O Capability: Aligned writes of 32 KiB are atomic."""
comptime SQLITE_IOCAP_ATOMIC64K: c_int = 256
"""SQLITE I/O Capability: Aligned writes of 64 KiB are atomic."""
comptime SQLITE_IOCAP_SAFE_APPEND: c_int = 512
"""SQLITE I/O Capability: When data is appended, the file size grows only after the data is written."""
comptime SQLITE_IOCAP_SEQUENTIAL: c_int = 1024
"""SQLITE I/O Capability: Writes reach storage in the order they are issued."""
comptime SQLITE_IOCAP_UNDELETABLE_WHEN_OPEN: c_int = 2048
"""SQLITE I/O Capability: Files cannot be deleted while they are open."""
comptime SQLITE_IOCAP_POWERSAFE_OVERWRITE: c_int = 4096
"""SQLITE I/O Capability: A power loss while writing never changes bytes outside the range being written."""
comptime SQLITE_IOCAP_IMMUTABLE: c_int = 8192
"""SQLITE I/O Capability: The file never changes while it is open, so locking and change detection can be skipped."""
comptime SQLITE_IOCAP_BATCH_ATOMIC: c_int = 16384
"""SQLITE I/O Capability: The file supports batch-atomic writes via SQLITE_FCNTL_BEGIN_ATOMIC_WRITE."""
