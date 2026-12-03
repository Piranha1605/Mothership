import AppKit

/// The menu bar as the self-test and the click probe use it. AppKit brings titles and
/// `isEnabled` up to date only when a menu opens; reading them without that gave stale
/// answers twice (KIFinders docs/FIXLOG.md, S-005 and S-009). So every lookup, every `isEnabled` read and
/// every choice here first updates the menu as opening it does; choosing then sends the item's
/// action to its target as the menu does.
@MainActor
enum MenuBarProbe {
    /// The titles of the top-level menus („Mothership“, „Ablage“, …).
    static var menuTitles: [String] {
        NSApp.mainMenu?.items.map { $0.submenu?.title ?? $0.title } ?? []
    }

    /// The first item of a top-level menu that matches, up to date.
    static func item(in menu: String, where matches: (NSMenuItem) -> Bool) -> NSMenuItem? {
        guard let top = NSApp.mainMenu?.items.first(where: { ($0.submenu?.title ?? $0.title) == menu })?.submenu else { return nil }
        update(top)
        return top.items.first(where: matches)
    }

    /// An item with this title anywhere in the menu bar, submenus included, up to date.
    static func item(titled title: String) -> NSMenuItem? {
        allItems(includingSubmenus: true).first { $0.title == title }.map { item in
            if let menu = item.menu { update(menu) }
            return item
        }
    }

    /// Every item of the menu bar that is not a submenu, submenus searched.
    static var allItems: [NSMenuItem] { allItems(includingSubmenus: false) }

    /// Whether the item works right now, as the open menu would show it; nil without an item.
    static func isEnabled(_ item: NSMenuItem?) -> Bool? {
        guard let item else { return nil }
        if let menu = item.menu { update(menu) }
        return item.isEnabled
    }

    /// Chooses the item the way the menu does: updated as the open menu is, then its action to its
    /// target. SwiftUI takes the action away from an item that did not work at its last update and
    /// gives it back only with the next one (a model chosen since then: Im Finder zeigen had none).
    /// False without an item or an action.
    @discardableResult
    static func choose(_ item: NSMenuItem?) -> Bool {
        guard let item else { return false }
        if let menu = item.menu { update(menu) }
        guard let action = item.action else { return false }
        return NSApp.sendAction(action, to: item.target, from: item)
    }

    /// What opening the menu does: its delegate refreshes titles, then AppKit validates the items.
    private static func update(_ menu: NSMenu) {
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
    }

    private static func allItems(includingSubmenus: Bool) -> [NSMenuItem] {
        func items(_ menu: NSMenu?) -> [NSMenuItem] {
            (menu?.items ?? []).flatMap { [$0] + items($0.submenu) }
        }
        return items(NSApp.mainMenu).filter { includingSubmenus || $0.submenu == nil }
    }
}
