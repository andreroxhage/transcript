// grid: boards
import SwiftUI

/// Where each corner starts to turn, as on the boards (`--R`): 1.528 times the radius of SwiftUI's continuous corner.
nonisolated struct Corners: Equatable {
    var topLeading, topTrailing, bottomTrailing, bottomLeading: CGFloat

    init(topLeading: CGFloat, topTrailing: CGFloat, bottomTrailing: CGFloat, bottomLeading: CGFloat) {
        (self.topLeading, self.topTrailing, self.bottomTrailing, self.bottomLeading) = (topLeading, topTrailing, bottomTrailing, bottomLeading)
    }
    init(all: CGFloat) { self.init(topLeading: all, topTrailing: all, bottomTrailing: all, bottomLeading: all) }

    func map(_ change: (CGFloat) -> CGFloat) -> Corners {
        Corners(topLeading: change(topLeading), topTrailing: change(topTrailing), bottomTrailing: change(bottomTrailing), bottomLeading: change(bottomLeading))
    }

    func path(in rect: CGRect) -> Path { Self.path(map { $0 / 1.528 }, .continuous, in: rect) }

    /// An edge inside the box; fill it even-odd.
    func ring(in rect: CGRect, width: CGFloat) -> Path {
        var ring = path(in: rect)
        ring.addPath(map { max(0, $0 - width) }.path(in: rect.insetBy(dx: width, dy: width)))
        return ring
    }

    /// The box as its inset shadows see it on the boards, with round corners; `spread` smaller.
    func roundPath(in rect: CGRect, spread: CGFloat = 0) -> Path {
        Self.path(map { max(0, $0 * 0.7 - spread) }, .circular, in: rect.insetBy(dx: spread, dy: spread))
    }

    private static func path(_ radii: Corners, _ style: RoundedCornerStyle, in rect: CGRect) -> Path {
        UnevenRoundedRectangle(topLeadingRadius: radii.topLeading, bottomLeadingRadius: radii.bottomLeading,
                               bottomTrailingRadius: radii.bottomTrailing, topTrailingRadius: radii.topTrailing, style: style).path(in: rect)
    }
}

extension GraphicsContext {
    /// CSS's inset shadows, which SwiftUI has without the spread: the outside of a smaller or larger box, blurred. Clip to the box first.
    func insets(_ shades: [Shade], in box: CGRect, corners: Corners, zoom: CGFloat = 1) {
        for shade in shades.reversed() where shade.kind == .inset {
            drawLayer { layer in
                // The boards' light edge, `1px`, is this soft in WebKit: 1 pt, not a half.
                if shade.blur > 0 { layer.addFilter(.blur(radius: max(1, shade.radius * zoom))) }
                let spread = shade.spread * zoom
                var outside = Path(box.insetBy(dx: -2 * box.width, dy: -2 * box.height))
                outside.addPath(corners.roundPath(in: box.offsetBy(dx: shade.x * zoom, dy: shade.y * zoom), spread: spread))
                layer.fill(outside, with: .color(shade.color), style: FillStyle(eoFill: true))
            }
        }
    }

    /// CSS's drop-shadows: each also of the shadows before it.
    func dropping(_ shades: [Shade], zoom: CGFloat = 1, _ draw: (GraphicsContext) -> Void) {
        guard let last = shades.last else { return draw(self) }
        drawLayer { layer in
            layer.addFilter(.shadow(color: last.color, radius: last.radius * zoom, x: last.x * zoom, y: last.y * zoom))
            layer.drawLayer { $0.dropping(shades.dropLast(), zoom: zoom, draw) }
        }
    }
}

/// The boards' icons, in their own words (`tool.sh source <board> markup`). A sprint adds those it needs.
enum Glyph: String {
    case share = #"<path d="M8 9.500V1.750M5.250 4.250L8 1.500l2.750 2.750M4.500 6.750H3.250v7.500h9.500v-7.500H11.500"/>"#
    case copy = #"<rect x="5.500" y="5.500" width="8.750" height="8.750" rx="2"/><path d="M10.500 5.500V3.750a2 2 0 0 0-2-2H3.750a2 2 0 0 0-2 2V8.500a2 2 0 0 0 2 2h1.750"/>"#
    case microphone = #"<rect x="5.75" y="1.75" width="4.5" height="7.5" rx="2.25"/><path d="M3 7.500a5 5 0 0 0 10 0M8 12.500v2"/>"#
    case check = #"<path d="M3.500 8.500l3 3 6-7"/>"#
    case play = #"<path fill="black" stroke="none" d="M4.500 2.600v10.800c0 .400.400.600.700.400l8.300-5.400c.300-.200.300-.600 0-.800L5.200 2.200c-.300-.200-.700 0-.700.400z"/>"#
    case pause = #"<rect fill="black" stroke="none" x="3.500" y="2.500" width="3.250" height="11" rx="1"/><rect fill="black" stroke="none" x="9.250" y="2.500" width="3.250" height="11" rx="1"/>"#
    case record = #"<circle fill="black" stroke="none" cx="8" cy="8" r="6"/>"#
    case stop = #"<rect fill="black" stroke="none" x="2.500" y="2.500" width="11" height="11" rx="2"/>"#
    case clear = #"<path d="M4 4l8 8M12 4l-8 8"/>"#
    case search = #"<circle cx="7" cy="7" r="4.750"/><path d="M10.600 10.600L14 14"/>"#
    case star = #"<path d="M8 1.900l1.850 3.800 4.150.600-3 2.900.700 4.150L8 11.400l-3.700 1.950.700-4.150-3-2.900 4.150-.600z"/>"#
    /// A long meeting's ruler's (`.lm-st`), filled and without a line.
    case rulerStar = #"<path fill="black" stroke="none" d="M8 1.200l2.100 4.300 4.700.700-3.400 3.300.800 4.700L8 12l-4.200 2.200.800-4.700L1.200 6.200l4.700-.700z"/>"#
    case starOn = #"<path fill="black" d="M8 1.900l1.850 3.800 4.150.600-3 2.900.700 4.150L8 11.400l-3.700 1.950.700-4.150-3-2.900 4.150-.600z"/>"#
    case transcript = #"<path d="M4.500 1.750h4.750l3.250 3.250v9.250h-9V2.750a1 1 0 0 1 1-1zM6 8h4M6 11h4"/>"#
    case recording = #"<circle cx="8" cy="8" r="6.250"/><circle cx="8" cy="8" r="3" fill="black" stroke="none"/>"#
    case waiting = #"<circle cx="8" cy="8" r="6.250"/><path d="M8 4.500V8l2.400 1.600"/>"#
    case anonymized = #"<path d="M2.250 3h11.500M2.250 13h7"/><path d="M2 8h12" stroke-width="4.500" stroke-linecap="butt"/>"#
    case summarized = #"<rect x="2.750" y="1.750" width="10.500" height="12.500" rx="1.750"/><path d="M8 5.250h2.500M8 8h2.500M8 10.750h2.500M5.600 5.250h.010M5.600 8h.010M5.600 10.750h.010"/>"#
    case failed = #"<path d="M8 2.250l6.250 11.250H1.750zM8 6.500v3.250M8 11.600v.010"/>"#
    case addFile = #"<path d="M8.500 14.250H3.500V2.750a1 1 0 0 1 1-1h4.750l3.250 3.250v3M12 10.500v4.500M9.750 12.750h4.500"/>"#
    case folder = #"<path d="M1.750 4.250a1.250 1.250 0 0 1 1.250-1.250h3l1.500 1.750h5.500a1.250 1.250 0 0 1 1.250 1.250v6a1.250 1.250 0 0 1-1.250 1.250H3a1.250 1.250 0 0 1-1.250-1.250z"/>"#
    case waveform = #"<path d="M2 6.500v3M5 4.500v7M8 2.250v11.500M11 5v6M14 6.500v3"/>"#
    case settings = #"<path d="M2 4.500h6M12 4.500h2M2 11.500h2M8 11.500h6"/><circle cx="10" cy="4.500" r="1.750"/><circle cx="6" cy="11.500" r="1.750"/>"#
    case ai = #"<path d="M8 1.750l1.500 4.750L14.250 8 9.500 9.500 8 14.250 6.500 9.500 1.750 8 6.500 6.500z"/>"#
    case vocabulary = #"<path d="M3.500 2.500h7.500a1.500 1.500 0 0 1 1.500 1.500v9.500H5A1.500 1.500 0 0 1 3.500 12z"/><path d="M6 5.500h4M6 8h4"/>"#
    case lock = #"<rect x="3.250" y="7" width="9.500" height="6.750" rx="1.750"/><path d="M5.250 7V5a2.750 2.750 0 0 1 5.500 0v2"/>"#
    case warning = #"<path d="M8 2.200l6.300 11.300H1.700z"/><path d="M8 6.400v3.400M8 11.700v.100"/>"#
    case speaker = #"<path d="M2.500 6v4h2.500l3.500 3V3L5 6zM10.800 5.700a3.400 3.400 0 0 1 0 4.600"/>"#
    /// Onboarding's (S48): a page of text, this Mac, the sound it plays, and a smaller play.
    case document = #"<path d="M4.5 1.75h4.75l3 3v8.5a1 1 0 0 1-1 1h-6.75a1 1 0 0 1-1-1V2.75a1 1 0 0 1 1-1z"/><path d="M5.75 7.75h4.5M5.75 10.25h4.5M5.75 5.25h1.5"/>"#
    case laptop = #"<rect x="2.75" y="3.25" width="10.5" height="7" rx="1"/><path d="M1.25 12.75h13.5"/>"#
    case callAudio = #"<path d="M2.25 6v4h2.5l3.5 3V3l-3.5 3z"/><path d="M10.75 5.75a3 3 0 0 1 0 4.5M12.75 3.75a6 6 0 0 1 0 8.5"/>"#
    case sample = #"<path fill="black" stroke="none" d="M5 3.25v9.5l7.5-4.75z"/>"#
    /// Projects' (S56): Add Project's plus.
    case plus = #"<path d="M8 3v10M3 8h10"/>"#
    /// The project key's when its folder is gone (S56-G6).
    case folderGone = #"<path d="M1.750 4.250a1.250 1.250 0 0 1 1.250-1.250h3l1.500 1.750h5.500a1.250 1.250 0 0 1 1.250 1.250v6a1.250 1.250 0 0 1-1.250 1.250H3a1.250 1.250 0 0 1-1.250-1.250z" stroke-dasharray="2.2 2.2"/>"#
    /// Folder not found's (`.pj-w`).
    case caution = #"<path d="M8 2.250l6 10.500H2z"/><path d="M8 6.750v2.500M8 11.250h.010"/>"#
    /// Claude Code in the Connect App sheet: a command, with no app icon of its own.
    case terminal = #"<rect x="1.750" y="2.750" width="12.500" height="10.500" rx="2"/><path d="M4.750 6.250L6.750 8l-2 1.750M8.250 10h3"/>"#
    /// A menu line that opens another menu (`.pm-r`).
    case more = #"<path d="M3 3l4 4-4 4"/>"#
    case chevron = #"<path d="M2 5l3-3 3 3M2 9l3 3 3-3"/>"#
    case up = #"<path d="M5 10.500V1.500M1.500 5L5 1.500 8.500 5"/>"#
    case down = #"<path d="M5 1.500v9M1.500 7L5 10.500 8.500 7"/>"#

    /// The box it is drawn in.
    private var box: CGSize { [.chevron, .more].contains(self) ? CGSize(width: 10, height: 14) : [.up, .down].contains(self) ? CGSize(width: 10, height: 12) : CGSize(width: 16, height: 16) } // grid: ok the boards' icon boxes

    /// So many points high, to be colored by `foregroundStyle`.
    fileprivate func image(_ height: CGFloat) -> NSImage? {
        if let image = Self.images[self]?[height] { return image }
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="\(box.width * height / box.height)" height="\(height)" viewBox="0 0 \(box.width) \(box.height)">\
            <g fill="none" stroke="black" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">\(rawValue)</g></svg>
            """
        let image = NSImage(data: Data(svg.utf8))
        image?.isTemplate = true
        Self.images[self, default: [:]][height] = image
        return image
    }

    private static var images: [Glyph: [CGFloat: NSImage]] = [:]
}

struct GlyphImage: View {
    let glyph: Glyph
    let size: CGFloat

    init(_ glyph: Glyph, size: CGFloat = 16) { (self.glyph, self.size) = (glyph, size) }

    var body: some View {
        if let image = glyph.image(size) { Image(nsImage: image) }
    }
}
