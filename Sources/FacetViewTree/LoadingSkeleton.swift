import FacetCore

/// What the tree panel shows at one moment: the mac desktop its "Desktop N"
/// band names, the tree's rows (captions, badges, the search filter, the
/// active-workspace emphasis) and the focus fill. Compared, never rendered —
/// `LoadingSkeleton` uses two of these to tell "still the desktop we are
/// leaving" from "new content". The keyboard cursor is left out on purpose:
/// moving it changes nothing the skeleton is there to hide.
public struct TreeShownContent: Equatable, Sendable {
    let macDesktop: Int?
    let rows: [TreeRowSpec]
    let selection: Set<TreeItemID>
}

/// The loading skeleton (`facet view --open tree --loading MS`). macOS gives no
/// hook before a mac-desktop switch, so an external tool (chord) fires
/// `--loading` just BEFORE the switch keys and the panel covers the tree
/// until the new desktop's content arrives — the shared `.canJoinAllSpaces`
/// panel then never flashes the previous desktop's tree. Memory:
/// facet-per-native-space-ws.
///
/// The rule: the skeleton holds while every refresh still shows what the tree
/// showed when it went up (a refresh mid-switch returns the desktop being
/// left), and drops the moment it shows anything else. The Controller's
/// timer is only the upper bound (`clear`). Pure, so the rule is testable
/// without a panel.
public struct LoadingSkeleton: Sendable {
    /// What the tree showed when the skeleton went up; nil = no skeleton.
    private var heldOver: TreeShownContent?

    public init() {}

    public var isShown: Bool { heldOver != nil }

    /// Raise the skeleton over `current` — the content the switch is about to
    /// replace. Raising it again re-takes the yardstick.
    public mutating func show(over current: TreeShownContent) {
        heldOver = current
    }

    /// Feed what the tree shows now (after a refresh). Returns true when this
    /// call dropped the skeleton because new content arrived.
    @discardableResult
    public mutating func settle(on current: TreeShownContent) -> Bool {
        guard let held = heldOver, held != current else { return false }
        heldOver = nil
        return true
    }

    /// Drop the skeleton whatever the tree shows (the `MS` cap).
    public mutating func clear() { heldOver = nil }
}

extension TreeViewModel {
    /// What the tree shows now, on mac desktop `macDesktop` — the loading
    /// skeleton's yardstick.
    public func shownContent(macDesktop: Int?) -> TreeShownContent {
        TreeShownContent(macDesktop: macDesktop, rows: rows, selection: selection)
    }
}
