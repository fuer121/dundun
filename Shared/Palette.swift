import SwiftUI
import CoreText

enum Spacing {
    static let inline: CGFloat = 4
    static let related: CGFloat = 12
    static let group: CGFloat = 32
    static let page: CGFloat = 20
}

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    static let canvas = Color.black
    static let surface = Color(rgb: 0x161616)
    static let line = Color(rgb: 0x2A2A2A)
    static let ink = Color.white
    static let muted = Color(rgb: 0x9E9EA0)
    static let captionInk = Color(rgb: 0x6B6B6E)
    static let volt = Color(rgb: 0xD4FF00)
    static let box = Color(rgb: 0x27292B)
    static let lid = Color(rgb: 0x3B3D40)
    static let stock = Color(rgb: 0xF4F4F2)
}

extension Font {
    static func result(_ size: CGFloat) -> Font { .custom("Futura-CondensedExtraBold", fixedSize: size) }
    static func heading(_ size: CGFloat = 46) -> Font { .custom("PingFangSC-Semibold", fixedSize: size) }
}

struct CodeLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(verbatim: text.uppercased()).font(.custom("HelveticaNeue-Bold", fixedSize: 11))
            .tracking(1.2).lineLimit(1).minimumScaleFactor(0.65)
    }
}

/// Measure the actual outlines, including overshoot and side bearings. One scale
/// fits both axes; the path is never stretched or cut by a text line box.
struct ResultNumber: View {
    private static let face = CTFontCreateWithName("Futura-CondensedExtraBold" as CFString, 100, nil)
    private let text: String
    private let outline: Path
    private let bounds: CGRect
    var ratio: CGFloat { bounds.isEmpty ? 1 : bounds.width / bounds.height }

    init(_ text: String) {
        self.text = text
        let font = Self.face
        let chars = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        var widths = [CGSize](repeating: .zero, count: chars.count)
        CTFontGetGlyphsForCharacters(font, chars, &glyphs, chars.count)
        CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &widths, glyphs.count)
        var x: CGFloat = 0
        let path = CGMutablePath()
        for (i, glyph) in glyphs.enumerated() {
            if let shape = CTFontCreatePathForGlyph(font, glyph, nil) {
                path.addPath(shape, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x, ty: 0))
            }
            x += widths[i].width
        }
        outline = Path(path)
        bounds = path.boundingBoxOfPath
    }

    var body: some View {
        if bounds.isEmpty {
            Text(text).font(.result(60)).lineLimit(1).minimumScaleFactor(0.1)
        } else {
            Color.clear.aspectRatio(bounds.width / bounds.height, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        let scale = min(proxy.size.width / bounds.width, proxy.size.height / bounds.height)
                        outline.applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                            tx: -bounds.minX * scale, ty: -bounds.minY * scale)).fill()
                    }
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(text)
        }
    }
}

struct Rule: View {
    var color: Color = .line
    var width: CGFloat = 0.5
    var body: some View { color.frame(height: width).accessibilityHidden(true) }
}

struct PillStyle: ButtonStyle {
    var fill: Color = .ink
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(Color.canvas)
            .padding(.horizontal, 12)
            #if os(watchOS)
            .frame(maxWidth: .infinity, minHeight: 38)
            #else
            .frame(maxWidth: .infinity, minHeight: 52)
            #endif
            .background(fill, in: Capsule()).contentShape(Capsule())
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}
