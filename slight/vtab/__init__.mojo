"""Virtual table support: generic `VTab`/`VTabCursor` machinery for SQLite virtual tables."""
from slight.vtab.index_info import (
    DistinctMode,
    FilterArgs,
    IndexConstraint,
    IndexConstraintOp,
    IndexInfo,
    IndexOrderBy,
    InValues,
)
from slight.vtab.update import ConflictMode, UpdateArgs

from slight.vtab.vtab import (
    VTabBestIndexFn,
    VTabBox,
    VTabColumnFn,
    VTabConnectFn,
    VTabConnectResult,
    VTabCursorBox,
    VTabDeleteFn,
    VTabDestroyFn,
    VTabEofFn,
    VTabFilterFn,
    VTabInsertFn,
    VTabNextFn,
    VTabOpenFn,
    VTabRowidFn,
    VTabTransactionFn,
    VTabUpdateFn,
    make_read_only_module,
    make_update_module,
    no_destroy,
    no_transaction,
)
