import Cocoa

class Menubar {
    static var statusItem: NSStatusItem? { statusItemLifecycle.item }
    private struct Commands {
        let callout: PermissionCallout
        let permissionItems: [NSMenuItem]
    }

    private static var commands: Commands?
    static var isInitialized: Bool { commands != nil }
    static let menu = NSMenu(title: App.name)
    private static let menuDelegate = MenubarMenuDelegate()
    private static let statusItemLifecycle = StatusItemLifecycle(
        create: makeStatusItem, update: loadPreferredIcon, observeRemoval: StatusMenu.observeRemoval,
        remove: removeStatusItem, onUserRemoval: {
            Preferences.set("menubarIconShown", "false")
        })

    static func initialize() {
        guard !isInitialized else { return }
        menu.delegate = menuDelegate
        let permissionCalloutMenuItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        let callout = PermissionCallout()
        permissionCalloutMenuItem.view = callout
        StatusMenu.install(
            menu: menu,
            show: .init(NSLocalizedString("Show", comment: "Menubar option"), #selector(App.showUiFromShortcut0), App.self),
            settings: .init(NSLocalizedString("Settings…", comment: "Menubar option"), #selector(App.showSettingsWindow), App.self),
            updates: .init(NSLocalizedString("Check for updates…", comment: "Menubar option"), #selector(App.checkForUpdatesNow), App.self),
            permissions: .init(NSLocalizedString("Check permissions…", comment: "Menubar option"), #selector(App.checkPermissions), App.self),
            about: .init(String(format: NSLocalizedString("About %@", comment: "Menubar option. %@ is KeyTab"), App.name), #selector(presentApplicationInfo), self),
            logs: .init(NSLocalizedString("Debug Logs", comment: "Menubar option"), #selector(App.showDebugLogsWindow), App.self),
            repository: .init(NSLocalizedString("KeyTab on GitHub", comment: ""), App.repositoryAction, App.self),
            quit: .init(String(format: NSLocalizedString("Quit %@", comment: "%@ is KeyTab"), App.name), #selector(quit(_:)), self))
        commands = Commands(callout: callout, permissionItems: [permissionCalloutMenuItem, .separator()])
        // Configure the icon during insertion. Changing the imageless button after the first layout can trigger _NSDetectedLayoutRecursion.
        applyMenubarIconPreferences()
        #if DEBUG
        installQAMenuMiddleClickMonitor()
        #endif
    }

    // Tahoe infers symbols for About and Quit from their action selectors.
    @objc private static func presentApplicationInfo() {
        App.showAboutWindow()
    }

    @objc private static func quit(_ sender: NSMenuItem) {
        App.shared.terminate(sender)
    }

    #if DEBUG
    private static var qaMenuMiddleClickMonitor: Any?

    // NSStatusBarButton does not forward middle clicks to its action.
    private static func installQAMenuMiddleClickMonitor() {
        qaMenuMiddleClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { event in
            guard event.buttonNumber == 2,
                  let buttonWindow = statusItem?.button?.window,
                  event.window === buttonWindow else { return event }
            QAMenu.toggleVisibility()
            return nil
        }
    }
    #endif

    static func refreshPermissionCallout() {
        guard let commands else { return }
        let subject = PermissionCalloutResolver.subject(ScreenRecordingPermission.status, using: Preferences.recordingFeatures)
        if let subject { commands.callout.update(subject) }
        // AppKit can still show hidden menu items with a custom view.
        for (index, item) in commands.permissionItems.enumerated() {
            if subject == nil {
                if menu.items.contains(item) { menu.removeItem(item) }
            } else if !menu.items.contains(item) {
                menu.insertItem(item, at: index)
            }
        }
    }

    @objc static func statusItemOnClick() {
        // NSApp.currentEvent == nil if the icon is "clicked" through VoiceOver
        if let type = NSApp.currentEvent?.type, type != .leftMouseDown {
            App.showUiFromShortcut0()
        } else {
            popUpMenu()
        }
    }

    // A permanent menu swallows right clicks. performClick anchors the menu to the icon and returns after tracking ends.
    static func popUpMenu() {
        guard let statusItem, let button = statusItem.button else { return }
        statusItem.menu = menu
        defer { statusItem.menu = nil }
        button.performClick(nil)
    }

    static func menubarIconCallback(_: NSControl?) {
        guard isInitialized else { return }
        applyMenubarIconPreferences()
    }

    static private func applyMenubarIconPreferences() {
        statusItemLifecycle.setVisible(Preferences.menubarIconShown)
    }

    private static func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.toolTip = App.name
        item.button?.target = self
        item.button?.action = #selector(statusItemOnClick)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        return item
    }

    private static func removeStatusItem(_ item: NSStatusItem) {
        // On macOS 15.8.1 a hidden status item could intercept Apple-menu clicks (AltTab #6142). Remove it completely.
        NSStatusBar.system.removeStatusItem(item)
    }


    private static func loadPreferredIcon(_ statusItem: NSStatusItem) {
        guard let button = statusItem.button else { return }
        button.image = Preferences.menubarIcon.image()
        statusItem.isVisible = true
        button.imageScaling = .scaleProportionallyUpOrDown
    }

}

extension MenubarIconPreference {
    func image() -> NSImage {
        // AppKit keeps a 22-point working band even on the taller menu bar in Tahoe.
        let image = NSImage.initCopy(asset)
        image.isTemplate = isTemplate
        image.size = NSSize(width: 22, height: 22)
        return image
    }
}

private final class MenubarMenuDelegate: NSObject, NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        Menubar.refreshPermissionCallout()
    }
}

final class PermissionCallout: StackView {
    private let label = NSTextField(wrappingLabelWithString: "")
    private let button = NSButton()

    convenience init() {
        self.init([], .vertical, false, top: 8, right: 15, bottom: 10, left: 15)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.textColor = .white
        label.preferredMaxLayoutWidth = 250
        label.isSelectable = false
        label.addOrUpdateConstraint(label.widthAnchor, 250)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.attributedTitle = NSAttributedString(string: NSLocalizedString("Grant permission", comment: "Menubar callout button"), attributes: [NSAttributedString.Key.foregroundColor: NSColor.white])
        addArrangedSubview(label)
        addArrangedSubview(button)
        fit()
        wantsLayer = true
        layer?.backgroundColor = NSColor.purple.cgColor
    }

    // AppKit menu tracking swallows button actions in custom views. Route the mouse release through the container (AltTab #5771).
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) != nil ? self : nil
    }

    override func mouseUp(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        guard button.frame.contains(location) else { return }
        enclosingMenuItem?.menu?.cancelTracking()
        PermissionsWindow.grantScreenRecording()
    }

    func update(_ dependentFeatures: PermissionCalloutResolver.Features) {
        let message = Self.message(dependentFeatures)
        guard label.stringValue != message else { return }
        label.stringValue = message
        // The last required height would otherwise constrain fittingSize and clip the final line (AltTab #5771).
        constraints.filter {
            ($0.firstAnchor == widthAnchor || $0.firstAnchor == heightAnchor) && $0.secondAnchor == nil
        }.forEach { $0.isActive = false }
        fit()
    }

    static func message(_ dependentFeatures: PermissionCalloutResolver.Features) -> String {
        let subject: String
        switch dependentFeatures {
            case .thumbnails: subject = NSLocalizedString("Thumbnails", comment: "")
            case .previews: subject = NSLocalizedString("Window previews", comment: "Menubar callout subject: the preview-selected-window feature")
            case .both: subject = NSLocalizedString("Thumbnails and window previews", comment: "Menubar callout subject")
        }
        return String(format: NSLocalizedString("KeyTab is running without Screen Recording permissions. %@ won’t show.", comment: "Menubar callout. %@ is one or more feature names, e.g. Thumbnails"), subject)
    }
}
