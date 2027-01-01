import Cocoa

enum Symbols: String {
    case circledPlusSign = "plus.circle"
    case circledMinusSign = "minus.circle"
    case circledSlashSign = "circle.slash"
    case circledNumber0 = "0.circle"
    case circledNumber10 = "10.circle"
    case circledStar = "star.circle"
    case filledCircledStar = "star.circle.fill"
    case circledInfo = "info.circle"
    case paintpalette
    case command
    case gearshape
    case handRaised = "hand.raised"
    case link
    case arrowTriangleBranch = "arrow.triangle.branch"
    case accessibility
    case display
    case plus
    case minus
    case minusCircleFill = "minus.circle.fill"
    case cursorarrowRays = "cursorarrow.rays"
    case pauseRectangle = "pause.rectangle"
    case magnifyingglass
    case moonphaseWaningGibbousInverse = "moonphase.waning.gibbous.inverse"
    case moonphaseLastQuarterInverse = "moonphase.last.quarter.inverse"
    case moonphaseWaningCrescentInverse = "moonphase.waning.crescent.inverse"
    case sparkles
    case sunMax = "sun.max"
    case moonFill = "moon.fill"
    case laptopcomputer
}

final class TileFontIconView: NSImageView {
    init(symbol: Symbols, size: CGFloat, color: NSColor) {
        let image = Self.makeSymbolImage(named: symbol.rawValue, size: size, color: color)
        super.init(frame: NSRect(origin: .zero, size: image.size))
        self.image = image
    }

    required init?(coder: NSCoder) { fatalError() }

    static func makeSymbolImage(named name: String, size: CGFloat, color: NSColor) -> NSImage {
        let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage(systemSymbolName: "questionmark.circle", accessibilityDescription: nil)!
        let configuration = NSImage.SymbolConfiguration(pointSize: (size * 0.85).rounded(), weight: .regular)
        return (base.withSymbolConfiguration(configuration) ?? base).tinted(color)
    }
}

final class DockBadgeView: NSView {
    struct Metrics: Equatable {
        static let maxDigits = 4
        let height: CGFloat
        let fontSize: CGFloat
        private let horizontalPadding: CGFloat
        private let appIcons: Bool

        init(iconWidth: CGFloat, style: AppearanceStylePreference) {
            let idealHeight = max((iconWidth * 0.43).rounded(), 11)
            fontSize = min(max((idealHeight * 0.57).rounded(), 8), 18)
            height = min(idealHeight, (fontSize / 0.57).rounded(.up))
            horizontalPadding = max(2, (height * 0.10).rounded())
            appIcons = style == .appIcons
        }

        func size(for text: String, width: CGFloat) -> NSSize {
            let minimum = appIcons && text.count > 1 ? height * 1.35 : height
            return NSSize(width: ceil(max(minimum, width + horizontalPadding * 2)), height: height)
        }
    }

    private struct Label {
        let string: NSAttributedString
        let size: NSSize

        init(_ text: String, font: NSFont) {
            string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white])
            size = string.size()
        }
    }

    private static let fillColor = NSColor(srgbRed: 1, green: 0.25, blue: 0.2, alpha: 0.9)
    let metrics: Metrics
    private let font: NSFont
    private var label: Label
    var text: String { label.string.string }

    init(metrics: Metrics) {
        self.metrics = metrics
        font = NSFont.systemFont(ofSize: metrics.fontSize)
        label = Label("0", font: font)
        let sample = String(repeating: "8", count: Metrics.maxDigits)
        let size = metrics.size(for: sample, width: Label(sample, font: font).size.width)
        super.init(frame: NSRect(origin: .zero, size: size))
    }

    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: NSSize { frame.size }

    func setText(_ value: String) {
        let next = value.prefix(Metrics.maxDigits + 1).count <= Metrics.maxDigits ? value : ""
        guard next != text else { return }
        label = Label(next, font: font)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let size = metrics.size(for: text, width: label.size.width)
        let rect = NSRect(x: (frame.width - size.width).rounded(), y: 0, width: size.width, height: size.height)
        let radius = rect.height / 2
        Self.fillColor.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        label.string.draw(at: NSPoint(x: rect.midX - label.size.width / 2, y: rect.midY - label.size.height / 2))
    }
}
