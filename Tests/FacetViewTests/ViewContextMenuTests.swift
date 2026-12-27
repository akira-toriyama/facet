import AppKit
import Testing
import FacetCore
import ThemeKitUI
@testable import FacetView

/// What facet's context menus hold, and how the one open menu behaves. The menu's
/// own drawing, keys and clicks are sill's, and tested there.
@MainActor
@Suite(.serialized)
struct ViewContextMenuTests {

    private typealias Item = ThemedMenu.MenuItem

    private func windowItems(tag: Bool) -> [Item] {
        ViewContextMenu.rows(ViewContextMenu.windowEntries([
            .init("Float", [.toggleFloat], icon: "SF:macwindow", section: "Action"),
            .init("Toggle orientation", [.toggleOrientation],
                  icon: "SF:arrow.triangle.2.circlepath", section: "Layout"),
            .init("Close window", [], close: true, icon: "SF:xmark", section: "Action"),
        ], onTag: tag ? {} : nil) { _ in })
    }

    // MARK: rows

    @Test func theWindowMenuGoesLayoutTagsAction() {
        let items = windowItems(tag: true)
        #expect(items.map(\.title) == ["Layout", "Toggle orientation", "Tags", "Tag",
                                       "Action", "Float", "Close window"])
        #expect(items.map(\.kind) == [.header, .item, .header, .item, .header, .item, .item])
        #expect(items.map(\.tint) == [.primary, .primary, .secondary, .secondary,
                                      .none, .none, .error])
        #expect(Set(items.map(\.id)).count == items.count)
    }

    @Test func aViewWithoutTagEditingHasNoTagRow() {
        #expect(windowItems(tag: false).map(\.title)
                == ["Layout", "Toggle orientation", "Action", "Float", "Close window"])
    }

    @Test func theLayoutMenuChecksTheCurrentModeAndPicksTheOneClicked() {
        var picked: [String] = []
        let items = ViewContextMenu.rows(ViewContextMenu.layoutEntries(
            modes: ["bsp", "stack"], current: "stack", onRename: { picked.append("rename") },
            pick: { picked.append($0) }))
        #expect(items.map(\.title) == ["Section", "Rename", "Layout", "bsp", "stack"])
        #expect(items.filter(\.isChecked).map(\.title) == ["stack"])
        for item in items { item.action?() }
        #expect(picked == ["rename", "bsp", "stack"])
    }

    // MARK: icons

    /// sill fits an image to the row's icon box, so a symbol must bring its own
    /// margin: a bare `minus` would be drawn as wide as the box.
    @Test func everyMenuIconIsATemplateOnTheSameSquare() throws {
        for spec in ["SF:minus", "SF:arrow.right.and.line.vertical.and.arrow.left",
                     layoutModeIcon("bsp")] {
            let icon = try #require(IconResolver.menuIcon(spec), "\(spec)")
            #expect(icon.isTemplate, "\(spec)")
            #expect(icon.size == NSSize(width: 26, height: 26), "\(spec)")
        }
        #expect(IconResolver.menuIcon("") == nil)
        #expect(IconResolver.menuIcon("SF:no.such.symbol") == nil)
    }

    // MARK: the open menu

    private func open(_ title: String, in host: NSWindow) {
        ViewContextMenu.open([Item(title) {}], title: title, at: NSPoint(x: 300, y: 300),
                             in: host, palette: resolve(.terminal))
    }

    /// The panels at the menus' level, the newest last.
    private var panels: [NSWindow] {
        NSApplication.shared.windows.filter { $0.level == ViewContextMenu.level }
            .sorted { $0.windowNumber < $1.windowNumber }
    }

    private func hostWindow() -> NSWindow {
        NSWindow(contentRect: NSRect(x: 200, y: 200, width: 200, height: 200),
                 styleMask: [.borderless], backing: .buffered, defer: true)
    }

    @Test func aSecondMenuTakesThePlaceOfTheFirst() {
        let host = hostWindow()
        #expect(!ViewContextMenu.isOpen)
        open("first", in: host)
        #expect(ViewContextMenu.isOpen)
        open("second", in: host)
        #expect(ViewContextMenu.isOpen)
        #expect(panels.filter(\.isVisible).count <= 1)
        ViewContextMenu.close()
        #expect(!ViewContextMenu.isOpen)
        #expect(panels.filter(\.isVisible).isEmpty)
    }

    /// The tree's panel changes height with every row, so another window that
    /// opens or closes must not take the menu away.
    @Test func aMenuStaysWhereItIsWhileItsHostMovesAndGrows() throws {
        let host = hostWindow()
        open("menu", in: host)
        defer { ViewContextMenu.close() }
        let frame = try #require(panels.last).frame
        host.setFrame(NSRect(x: 180, y: 120, width: 200, height: 320), display: false)
        #expect(ViewContextMenu.isOpen)
        #expect(try #require(panels.last).frame == frame)
    }

    /// The tag editor opens a menu over itself, and both would sit at
    /// `.popUpMenu`, where the window shown last is in front.
    @Test func aMenuSitsAboveTheInlineEditors() throws {
        open("menu", in: hostWindow())
        defer { ViewContextMenu.close() }
        let panel = try #require(panels.last)
        #expect(panel.level > .popUpMenu)
    }

    /// facet is `.regular` while the tree has the keyboard and `.accessory`
    /// otherwise. A menu panel that hides while its app is inactive never shows in
    /// the second, so a menu must not be kept from the first.
    @Test func aMenuOpenedByThePassiveTreeStaysUpWhileFacetIsInactive() throws {
        let host = hostWindow()
        let before = NSApplication.shared.activationPolicy()
        defer {
            ViewContextMenu.close()
            NSApplication.shared.setActivationPolicy(before)
        }
        open("keyboard", in: host)
        #expect(try #require(panels.last).hidesOnDeactivate)
        ViewContextMenu.close()
        try #require(NSApplication.shared.setActivationPolicy(.accessory))
        open("passive", in: host)
        #expect(!(try #require(panels.last).hidesOnDeactivate))
    }
}
