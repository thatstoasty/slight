"""Virtual table support: generic `VTab`/`VTabCursor` machinery for SQLite virtual tables."""
from slight.vtab.vtab import (
    VTabBox,
    VTabCursorBox,
    VTabConnectResult,
    VTabConnectFn,
    VTabBestIndexFn,
    VTabOpenFn,
    VTabFilterFn,
    VTabNextFn,
    VTabEofFn,
    VTabColumnFn,
    VTabRowidFn,
    VTabDestroyFn,
    VTabDeleteFn,
    VTabInsertFn,
    VTabUpdateFn,
    VTabTransactionFn,
    make_read_only_module,
    make_update_module,
    no_destroy,
    no_transaction,
)
from slight.vtab.update import ConflictMode, UpdateArgs
from slight.vtab.index_info import (
    DistinctMode,
    FilterArgs,
    InValues,
    IndexConstraint,
    IndexConstraintOp,
    IndexInfo,
    IndexOrderBy,
)
