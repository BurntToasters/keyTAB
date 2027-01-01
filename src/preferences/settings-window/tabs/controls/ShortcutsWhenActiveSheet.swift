import Cocoa

class ShortcutsWhenActiveSheet: SheetWindow {
    static let title = NSLocalizedString("Shortcuts when active", comment: "")
    private static let commands = LocalShortcut.allCases.map { (key: $0.rawValue, label: $0.label) }
    static let searchableStrings = [title] + commands.map { $0.label }

    override func makeContentView() -> NSView {
        let table = TableGroupView(title: Self.title, width: SheetWindow.width)
        for (key, label) in Self.commands {
            let input = CustomRecorderControl(Preferences.shortcut(key), true, key)
            _ = LabelAndControl.setupControl(input, key)
            ControlsTab.shortcutControls[key] = (input, label)
            _ = table.addRow(leftText: label, rightViews: input)
        }
        return table
    }

}
