"""Prepared statement cache used by `Connection.prepare_cached()`."""
from slight.raw_statement import RawStatement


comptime DEFAULT_STATEMENT_CACHE_CAPACITY = 16
"""The number of statements a new connection's cache holds before evicting the least recently used one."""


struct _CacheEntry(not Deinitable else "_CacheEntry must be explicitly destroyed. Use finalize()."):
    """A cached statement and the SQL text it was prepared from."""

    var key: String
    """The trimmed SQL text the statement was prepared from."""
    var stmt: RawStatement
    """The cached statement, reset and with its bindings cleared."""

    def __init__(out self, var key: String, var stmt: RawStatement):
        """Creates a cache entry.

        Args:
            key: The trimmed SQL text the statement was prepared from.
            stmt: The statement to cache.
        """
        self.key = key^
        self.stmt = stmt^

    def into_parts(deinit self) -> Tuple[RawStatement, String]:
        """Consumes the entry and returns what it holds.

        Returns:
            The cached statement and its key.
        """
        return (self.stmt^, self.key^)

    def finalize(deinit self):
        """Finalizes the cached statement."""
        _ = self.stmt^.finalize()


def _finalize_entry(var entry: _CacheEntry):
    """Finalizes a cache entry. Passed to `List.deinit_with()`.

    Args:
        entry: The entry to finalize.
    """
    entry^.finalize()


struct StatementCache(not Deinitable else "StatementCache must be explicitly destroyed. Use finalize().", Sized):
    """A least-recently-used cache of prepared statements, keyed by SQL text.

    Statements are taken out of the cache while in use and put back when the
    `Statement` that owns them is dropped, so the cache only ever holds idle
    statements. Lookup is a linear scan, which is fast at the small capacities
    a statement cache is meant for.
    """

    var entries: List[_CacheEntry]
    """Idle cached statements, least recently used first."""
    var capacity: Int
    """The maximum number of statements to keep. Zero disables caching."""

    def __init__(out self, capacity: Int = DEFAULT_STATEMENT_CACHE_CAPACITY):
        """Creates an empty cache.

        Args:
            capacity: The maximum number of statements to keep.
        """
        self.entries = List[_CacheEntry]()
        self.capacity = max(capacity, 0)

    def __len__(self) -> Int:
        """Returns the number of idle statements in the cache.

        Returns:
            The number of cached statements.
        """
        return len(self.entries)

    def find(self, key: StringSpan) -> Optional[Int]:
        """Returns the position of the cached statement for `key`, if there is one.

        Args:
            key: The trimmed SQL text to look up.

        Returns:
            The entry's index, or `None` on a cache miss.
        """
        # Search from the back: recently used statements are the most likely to be reused.
        for i in reversed(range(len(self.entries))):
            if self.entries[i].key == key:
                return i
        return None

    def take(mut self, index: Int) -> Tuple[RawStatement, String]:
        """Removes the entry at `index` (from `find()`) and returns its statement and key.

        The key is returned so the caller can pass it back to `put()` instead of allocating a new one.

        Args:
            index: The entry's index.

        Returns:
            The cached statement and its key.
        """
        return self.entries.pop(index).into_parts()

    def put(mut self, var key: String, var stmt: RawStatement):
        """Resets `stmt` and stores it as the most recently used entry.

        If a statement with the same key is already cached (because two copies of
        the same SQL were in use at once), the older one is finalized. If the cache
        is over capacity afterwards, the least recently used statements are finalized.

        Args:
            key: The trimmed SQL text the statement was prepared from.
            stmt: The statement to cache.
        """
        if self.capacity == 0:
            _ = stmt^.finalize()
            return

        _ = stmt.reset()
        _ = stmt.clear_bindings()

        for i in range(len(self.entries)):
            if self.entries[i].key == key:
                self.entries.pop(i).finalize()
                break

        self.entries.append(_CacheEntry(key^, stmt^))
        self._evict()

    def set_capacity(mut self, capacity: Int):
        """Changes the maximum number of cached statements, evicting the least recently used ones if needed.

        Args:
            capacity: The new capacity. Zero disables caching.
        """
        self.capacity = max(capacity, 0)
        self._evict()

    def flush(mut self):
        """Finalizes every cached statement, leaving the cache empty but usable."""
        while len(self.entries) > 0:
            self.entries.pop().finalize()

    def finalize(deinit self):
        """Finalizes every cached statement and destroys the cache."""
        self.entries^.deinit_with(_finalize_entry)

    def _evict(mut self):
        """Finalizes least recently used statements until the cache is within capacity."""
        while len(self.entries) > self.capacity:
            self.entries.pop(0).finalize()
