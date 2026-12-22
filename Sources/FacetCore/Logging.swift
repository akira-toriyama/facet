import LogKit

/// The process-wide logger: `/tmp/facet.log`, switched by `FACET_DEBUG`
/// (sill LogKit's family shape: the variable being set is the signal, there is
/// no `--debug` flag). `log.line` always reaches the file; `log.debug` only
/// while the switch is on, and with it on both levels mirror to stderr, so a
/// foreground run streams live while a brew / `open Facet.app` run stays quiet.
///
/// A global `let`, not an injected value, because every layer logs and facet
/// is one process. It lives in FacetCore so the adapter and view modules reach
/// it without crossing the layer rules. Guard work that only feeds a trace
/// with `log.debugEnabled`.
public let log = Log(app: "facet")
