import Cocoa

/// Stable menu items keep their shortcut targets and tracking state across openings.
enum StatusMenu {
    struct Action {
        let title: String
        let selector: Selector
        let target: AnyObject

        init(_ title: String, _ selector: Selector, _ target: AnyObject) {
            self.title = title
            self.selector = selector
            self.target = target
        }
    }

    static func install(menu: NSMenu, show: Action, settings: Action, updates: Action, permissions: Action,
                        about: Action, logs: Action, repository: Action, quit: Action) {
        func add(_ action: Action, key: String = "") {
            let item = menu.addItem(withTitle: action.title, action: action.selector, keyEquivalent: key)
            item.target = action.target
            if #available(macOS 27.0, *) { item.preferredImageVisibility = .hidden }
        }
        add(show)
        menu.addItem(.separator())
        add(settings, key: ",")
        add(updates)
        add(permissions)
        menu.addItem(.separator())
        add(about)
        add(logs)
        add(repository)
        menu.addItem(.separator())
        add(quit, key: "q")
    }

    static func observeRemoval(_ item: NSStatusItem, onRemoval: @escaping () -> Void) -> (() -> Void) {
        item.behavior = .removalAllowed
        let observation = item.observe(\.isVisible, options: [.old, .new]) { _, change in
            if change.oldValue == true && change.newValue == false {
                if Thread.isMainThread { onRemoval() }
                else { DispatchQueue.main.async { onRemoval() } }
            }
        }
        return { observation.invalidate() }
    }
}
