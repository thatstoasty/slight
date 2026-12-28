"""Opcodes for `sqlite3_test_control()`, which SQLite's own tests use."""
from std.ffi import c_int


comptime SQLITE_TESTCTRL_FIRST: c_int = 5
"""SQLITE Test Control Opcode: The smallest sqlite3_test_control opcode."""
comptime SQLITE_TESTCTRL_PRNG_SAVE: c_int = 5
"""SQLITE Test Control Opcode: Saves the state of the pseudo-random number generator."""
comptime SQLITE_TESTCTRL_PRNG_RESTORE: c_int = 6
"""SQLITE Test Control Opcode: Restores the pseudo-random number generator state saved by PRNG_SAVE."""
comptime SQLITE_TESTCTRL_PRNG_RESET: c_int = 7
"""SQLITE Test Control Opcode: Not used."""
comptime SQLITE_TESTCTRL_FK_NO_ACTION: c_int = 7
"""SQLITE Test Control Opcode: Makes foreign key ON UPDATE/ON DELETE actions behave as NO ACTION."""
comptime SQLITE_TESTCTRL_BITVEC_TEST: c_int = 8
"""SQLITE Test Control Opcode: Runs internal tests of the Bitvec object."""
comptime SQLITE_TESTCTRL_FAULT_INSTALL: c_int = 9
"""SQLITE Test Control Opcode: Installs a fault-injection callback."""
comptime SQLITE_TESTCTRL_BENIGN_MALLOC_HOOKS: c_int = 10
"""SQLITE Test Control Opcode: Installs hooks marking where malloc failures are benign."""
comptime SQLITE_TESTCTRL_PENDING_BYTE: c_int = 11
"""SQLITE Test Control Opcode: Sets the offset of the pending-byte lock page."""
comptime SQLITE_TESTCTRL_ASSERT: c_int = 12
"""SQLITE Test Control Opcode: Reports whether assert() statements are enabled."""
comptime SQLITE_TESTCTRL_ALWAYS: c_int = 13
"""SQLITE Test Control Opcode: Tests the ALWAYS() and NEVER() coverage macros."""
comptime SQLITE_TESTCTRL_RESERVE: c_int = 14
"""SQLITE Test Control Opcode: Not used."""
comptime SQLITE_TESTCTRL_JSON_SELFCHECK: c_int = 14
"""SQLITE Test Control Opcode: Enables extra self-checks in the JSON functions."""
comptime SQLITE_TESTCTRL_OPTIMIZATIONS: c_int = 15
"""SQLITE Test Control Opcode: Disables selected query planner optimizations."""
comptime SQLITE_TESTCTRL_ISKEYWORD: c_int = 16
"""SQLITE Test Control Opcode: Not used."""
comptime SQLITE_TESTCTRL_SCRATCHMALLOC: c_int = 17
"""SQLITE Test Control Opcode: Not used."""
comptime SQLITE_TESTCTRL_INTERNAL_FUNCTIONS: c_int = 17
"""SQLITE Test Control Opcode: Enables or disables SQL functions meant for internal use only."""
comptime SQLITE_TESTCTRL_LOCALTIME_FAULT: c_int = 18
"""SQLITE Test Control Opcode: Simulates failures in the localtime() system call."""
comptime SQLITE_TESTCTRL_EXPLAIN_STMT: c_int = 19
"""SQLITE Test Control Opcode: Not used."""
comptime SQLITE_TESTCTRL_ONCE_RESET_THRESHOLD: c_int = 19
"""SQLITE Test Control Opcode: Sets the threshold for resetting OP_Once opcodes."""
comptime SQLITE_TESTCTRL_NEVER_CORRUPT: c_int = 20
"""SQLITE Test Control Opcode: Asserts that the database file is never corrupt."""
comptime SQLITE_TESTCTRL_VDBE_COVERAGE: c_int = 21
"""SQLITE Test Control Opcode: Sets a callback for virtual machine branch coverage."""
comptime SQLITE_TESTCTRL_BYTEORDER: c_int = 22
"""SQLITE Test Control Opcode: Reports the byte order SQLite was compiled for."""
comptime SQLITE_TESTCTRL_ISINIT: c_int = 23
"""SQLITE Test Control Opcode: Reports whether sqlite3_initialize() has been called."""
comptime SQLITE_TESTCTRL_SORTER_MMAP: c_int = 24
"""SQLITE Test Control Opcode: Sets the maximum memory-mapped size used by the sorter."""
comptime SQLITE_TESTCTRL_IMPOSTER: c_int = 25
"""SQLITE Test Control Opcode: Creates imposter tables for low-level testing."""
comptime SQLITE_TESTCTRL_PARSER_COVERAGE: c_int = 26
"""SQLITE Test Control Opcode: Reports parser coverage information."""
comptime SQLITE_TESTCTRL_RESULT_INTREAL: c_int = 27
"""SQLITE Test Control Opcode: Makes the current function result an integer stored as REAL."""
comptime SQLITE_TESTCTRL_PRNG_SEED: c_int = 28
"""SQLITE Test Control Opcode: Seeds the pseudo-random number generator."""
comptime SQLITE_TESTCTRL_EXTRA_SCHEMA_CHECKS: c_int = 29
"""SQLITE Test Control Opcode: Enables or disables extra schema consistency checks."""
comptime SQLITE_TESTCTRL_SEEK_COUNT: c_int = 30
"""SQLITE Test Control Opcode: Gets the number of seeks performed on a connection."""
comptime SQLITE_TESTCTRL_TRACEFLAGS: c_int = 31
"""SQLITE Test Control Opcode: Gets or sets internal debug trace flags."""
comptime SQLITE_TESTCTRL_TUNE: c_int = 32
"""SQLITE Test Control Opcode: Adjusts internal tuning parameters."""
comptime SQLITE_TESTCTRL_LOGEST: c_int = 33
"""SQLITE Test Control Opcode: Tests the LogEst conversion functions."""
comptime SQLITE_TESTCTRL_USELONGDOUBLE: c_int = 34
"""SQLITE Test Control Opcode: Not used."""
comptime SQLITE_TESTCTRL_LAST: c_int = 34
"""SQLITE Test Control Opcode: The largest sqlite3_test_control opcode."""
