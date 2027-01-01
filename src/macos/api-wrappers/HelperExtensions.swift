import Cocoa
import Darwin
import Carbon.HIToolbox.Events
final class NoAnimationDelegate: NSObject, CALayerDelegate {
    static let shared = NoAnimationDelegate()
    func action(for layer: CALayer, forKey event: String) -> (any CAAction)? { NSNull() }
}
func noAnimation<T: CALayer>(_ make: () -> T) -> T {
    let layer = make()
    layer.delegate = NoAnimationDelegate.shared
    return layer
}
func caTransaction(_ body: () -> Void) {
    CATransaction.begin()
    defer { CATransaction.commit() }
    CATransaction.setDisableActions(true)
    body()
}
extension NSAppearance {
    func getThemeName() -> AppearanceThemePreference {
        let appearance = NSApp.effectiveAppearance.name
        return appearance == .darkAqua || appearance == .vibrantDark ? .dark : .light
    }
    var isDarkMode: Bool {
        bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}
extension NSColor {
    class var systemAccentColor: NSColor {
        NSColor.controlAccentColor
    }
    private static func dynamicAppearanceColor(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.isDarkMode ? dark : light }
    }
    class var tableSeparatorColor: NSColor {
        dynamicAppearanceColor(
            light: NSColor(srgbRed: 231 / 255, green: 231 / 255, blue: 231 / 255, alpha: 0.8),
            dark: NSColor(srgbRed: 53 / 255, green: 53 / 255, blue: 53 / 255, alpha: 0.8))
    }
    class var tableHoverColor: NSColor {
        dynamicAppearanceColor(
            light: NSColor(srgbRed: 235 / 255, green: 235 / 255, blue: 235 / 255, alpha: 0.8),
            dark: NSColor(srgbRed: 54 / 255, green: 54 / 255, blue: 54 / 255, alpha: 0.8))
    }
}
extension CALayer {
    func centerInSuperlayer(x: Bool = false, y: Bool = false) {
        guard let superlayer else { return }
        if x { frame.origin.x = ((superlayer.bounds.width - frame.width) / 2).rounded() }
        if y { frame.origin.y = ((superlayer.bounds.height - frame.height) / 2).rounded() }
    }
    func applyShadow(_ shadow: NSShadow?) {
        guard let shadow else { shadowOpacity = 0; return }
        shadowColor = shadow.shadowColor?.cgColor
        shadowOffset = shadow.shadowOffset
        shadowRadius = shadow.shadowBlurRadius
        shadowOpacity = 1.0
    }
}
extension NSView {
    func addSubviews(_ views: [NSView]) {
        subviews = subviews + views
    }
    func setSubviewAbove(_ view: NSView) {
        addSubview(view, positioned: .above, relativeTo: nil)
    }
}
extension Collection {
    subscript(safe index: Index) -> Element? {
        return indices.contains(index) ? self[index] : nil
    }
}
extension NSView {
    func moveIfNeeded(x: CGFloat, y: CGFloat) {
        let origin = NSPoint(x: x, y: y)
        if frame.origin != origin { setFrameOrigin(origin) }
    }
    func setHiddenIfNeeded(_ hidden: Bool) {
        if isHidden != hidden { isHidden = hidden }
    }
}
extension CALayer {
    func moveIfNeeded(x: CGFloat, y: CGFloat) {
        let origin = CGPoint(x: x, y: y)
        if frame.origin != origin { frame.origin = origin }
    }
}
extension NSView {
    func wrappedWithTitlebarPadding(_ padding: CGFloat = 10) -> NSView {
        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false
        translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: wrapper.topAnchor, constant: padding),
            leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
        ])
        return wrapper
    }
}
extension NSImage {
    static func initCopy(_ name: String) -> NSImage {
        return NSImage(named: name)!.copy() as! NSImage
    }
    static func fromSymbol(_ symbol: Symbols, pointSize: CGFloat, rotated180: Bool = false, margin: CGFloat = 0) -> NSImage {
        let base = NSImage(systemSymbolName: symbol.rawValue, accessibilityDescription: nil)!
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        let configured = base.withSymbolConfiguration(configuration) ?? base
        guard rotated180 || margin > 0 else { configured.isTemplate = true; return configured }
        let size = NSSize(width: configured.size.width + 2 * margin, height: configured.size.height + 2 * margin)
        let image = NSImage(size: size, flipped: false) { rect in
            let transform = NSAffineTransform()
            transform.translateX(by: rect.midX, yBy: rect.midY)
            if rotated180 { transform.rotate(byDegrees: 180) }
            transform.translateX(by: -rect.midX, yBy: -rect.midY)
            transform.concat()
            configured.draw(in: rect.insetBy(dx: margin, dy: margin))
            return true
        }
        image.isTemplate = true
        return image
    }
    func tinted(_ color: NSColor) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            color.set()
            rect.fill()
            self.draw(in: rect, from: NSRect(origin: .zero, size: self.size), operation: .destinationIn, fraction: 1.0)
            return true
        }
    }
}
extension CGImage {
    static func allNamed(_ imageName: String) -> [CGImage] {
        let imageURL = Bundle.main.url(forResource: imageName, withExtension: nil)!
        let imageSource = CGImageSourceCreateWithURL(imageURL as CFURL, nil)!
        let count = CGImageSourceGetCount(imageSource)
        return (0..<count).compactMap { CGImageSourceCreateImageAtIndex(imageSource, $0, nil) }
    }
    func size() -> NSSize {
        return NSSize(width: width, height: height)
    }
}
extension String {
    init(_ fourCharCode: FourCharCode) {
        self = NSFileTypeForHFSTypeCode(fourCharCode).trimmingCharacters(in: CharacterSet(charactersIn: "'"))
    }
}
enum SecondaryWindows {
    static var canBecomeKey = true
}
extension NSPanel {
    func applyFloatingPanelChrome() {
        isFloatingPanel = true
        animationBehavior = .none
        hidesOnDeactivate = false
        titleVisibility = .hidden
        backgroundColor = .clear
        collectionBehavior = .canJoinAllSpaces
        setAccessibilitySubrole(.unknown)
    }
}
extension NSSearchField {
    func applySearchStyle() {
        placeholderString = NSLocalizedString("Search", comment: "")
        sendsSearchStringImmediately = true
        sendsWholeSearchString = true
        bezelStyle = .roundedBezel
        if #available(macOS 26.0, *) {
            controlSize = .extraLarge
        } else {
            controlSize = .large
        }
    }
}
extension NotificationCenter {
    func removeObserver(_ observer: inout NSObjectProtocol?) {
        guard let token = observer else { return }
        removeObserver(token)
        observer = nil
    }
}
extension NSWindow {
    func applySecondaryWindowChrome(_ title: String, hiddenTitlebar: Bool = true) {
        self.title = title
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        if hiddenTitlebar {
            titleVisibility = .hidden
            titlebarAppearsTransparent = true
        }
    }
    func hideAppIfLastWindowIsClosed() {
        if (!NSApp.windows.contains { $0.isVisible && $0.className != "NSStatusBarWindow" && $0.windowNumber != windowNumber }) {
            App.shared.hide(nil)
        }
    }
    @discardableResult
    func setFrameAutosaveNameSafely(_ name: NSWindow.FrameAutosaveName) -> Bool {
        let key = "NSWindow Frame \(name)"
        let saved = UserDefaults.standard.object(forKey: key)
        let valid = (saved as? String).map { Self.isValidPersistedFrame($0) } ?? false
        if saved != nil && !valid {
            Logger.debug { "Dropping corrupt persisted frame for \(key)" }
            UserDefaults.standard.removeObject(forKey: key)
        }
        setFrameAutosaveName(name)
        return valid
    }
}
class ModifierFlags {
    static func sampleCombined(verifyKeys: Bool, _ completion: @escaping (HoldModifierSample) -> Void) {
        BackgroundWork.repeatingKeyQueue.async {
            let session = CGEventSource.flagsState(.combinedSessionState)
            let hardware = CGEventSource.flagsState(.hidSystemState)
            let up = verifyKeys && session.contains(.maskAlternate) && !hardware.contains(.maskAlternate) &&
                !CGEventSource.keyState(.hidSystemState, key: CGKeyCode(kVK_Tab)) &&
                !CGEventSource.keyState(.hidSystemState, key: CGKeyCode(kVK_Option)) &&
                !CGEventSource.keyState(.hidSystemState, key: CGKeyCode(kVK_RightOption))
            let sample = HoldModifierSample(session: NSEvent.ModifierFlags(rawValue: UInt(session.rawValue)),
                hardware: NSEvent.ModifierFlags(rawValue: UInt(hardware.rawValue)), optionAndTabUp: up)
            DispatchQueue.main.async { completion(sample) }
        }
    }
    static var current: NSEvent.ModifierFlags {
        return NSEvent.modifierFlags
    }
}
extension Optional {
    enum Error: Swift.Error {
        case unexpectedNil
    }
    func unwrapOrThrow() throws -> Wrapped {
        if let self { return self } else { throw Error.unexpectedNil }
    }
}
extension NSRunningApplication {
    func debugId() -> String { "(pid:\(processIdentifier) \(bundleIdentifier ?? bundleURL?.absoluteString ?? executableURL?.absoluteString ?? localizedName))" }
}
extension String.StringInterpolation {
    mutating func appendInterpolation<T>(_ value: T?) {
        if let value {
            appendInterpolation(value)
        } else {
            appendLiteral("nil")
        }
    }
}
extension CGEvent {
    struct PreparedTap {
        let port: CFMachPort
        fileprivate let input: RequiredInput
        fileprivate let source: CFRunLoopSource
        func attach() -> CFMachPort? {
            guard let loop = input.runLoop else {
                CFMachPortInvalidate(port)
                StartupRecovery.failed(input.rawValue)
                return nil
            }
            CFRunLoopAddSource(loop, source, .commonModes)
            return port
        }
    }
    static func createRequiredTap(_ input: RequiredInput, eventsOfInterest: CGEventMask,
                                  callback: @escaping CGEventTapCallBack) -> CFMachPort? {
        prepareRequiredTap(input, eventsOfInterest: eventsOfInterest, callback: callback)?.attach()
    }
    static func prepareRequiredTap(_ input: RequiredInput, eventsOfInterest: CGEventMask,
                                   callback: @escaping CGEventTapCallBack) -> PreparedTap? {
        precondition(Thread.isMainThread)
        guard !StartupRecovery.isRecovering else { return nil }
        #if DEBUG
        guard !StartupRecovery.shouldFail(input.rawValue) else {
            StartupRecovery.failed(input.rawValue)
            return nil
        }
        #endif
        guard let port = CGEvent.tapCreate(tap: input.location, place: .headInsertEventTap, options: input.options,
                                                  eventsOfInterest: eventsOfInterest, callback: callback, userInfo: nil) else {
            StartupRecovery.failed(input.rawValue)
            return nil
        }
        if !input.activeAtLaunch { CGEvent.tapEnable(tap: port, enable: false) }
        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            StartupRecovery.failed(input.rawValue)
            return nil
        }
        guard CFMachPortIsValid(port), StartupRecovery.installed(input) else {
            CFMachPortInvalidate(port)
            StartupRecovery.failed(input.rawValue)
            return nil
        }
        return PreparedTap(port: port, input: input, source: source)
    }
    static func reEnableTapIfNeeded(_ port: CFMachPort?, wanted: Bool) -> Bool {
        guard let port, wanted, CFMachPortIsValid(port), !CGEvent.tapIsEnabled(tap: port) else { return false }
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }
}
extension Timer {
    static func onMain(after delay: TimeInterval, tolerance: TimeInterval = 0,
                       mode: RunLoop.Mode = .common, _ action: @escaping () -> Void) -> Timer {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in
            precondition(Thread.isMainThread)
            action()
        }
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: mode)
        return timer
    }
}
