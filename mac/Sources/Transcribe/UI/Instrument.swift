// grid: boards
import CoreText
import SwiftUI
import TranscribeKit

/// The Instrument's tokens, with the boards' names and values (docs/design/instrument/SPEC.md "Tokens"). Views take colors, fills and
/// shadows only from here. mac/tools/board.sh compares every one with the boards (tokens.py).
enum Instrument {
    // MARK: Colors

    /// The window: what everything stands on or is cut into.
    static let plate = Color(light: 0xEFE8DC, dark: 0x29241E)
    static let ink = Color(light: 0x231F1A, dark: 0xEFE8DC)
    /// Secondary text, labels, quiet glyphs.
    static let ink2 = Color(light: 0x5F574D, dark: 0xB8AE9F)
    /// A word in a track that is not chosen.
    static let quiet = Color(light: 0x5F574D, dark: 0xDBD2C4)
    /// Paper and fields.
    static let sheet = Color(light: 0xFFFCF7, dark: 0x352F28)
    static let blue = Color(light: 0x3A5BA0, dark: 0x9DB6EC)
    /// Behind the playing turn.
    static let hi = Color(light: 0xFBE3C4, dark: 0x5E4227)
    static let one = Color(light: 0x2A5599, dark: 0x8FB1EE)
    static let two = Color(light: 0x8A4B12, dark: 0xD9A066)
    /// What a shadow is made of.
    static let s = Color(light: 0x3E2A10, dark: 0x000000)
    /// The lit edge under what is cut in.
    static let lip = Color(light: 0xFDFAF4, 1, dark: 0xFFEED2, 0.1)
    static let line = Color(light: 0xD9CFBF, dark: 0x3A342C)
    /// Edges that must reach 3:1.
    static let edge = Color(light: 0x75695B, dark: 0xA69C8E)
    static let lampOff = Color(light: 0x8B7E6C, dark: 0xA0968A)
    /// Coral: live only.
    static let lamp = Color(light: 0xC2452D, dark: 0xF48A6E)
    static let tick = Color(light: 0x8B7E6C, dark: 0x8A8073)
    static let tickLip = Color(light: 0xFBF7F0, 1, dark: 0x000000, 0.55)
    static let track = Color(light: 0xC9BEAC, dark: 0x5A5148)
    static let onInk = Color(light: 0xFFFCF7, dark: 0x17140F)
    static let onCo = Color(light: 0xFFFFFF, dark: 0x17140F)
    /// Behind an open menu: nothing.
    static let veil = Color.clear
    /// On glass: text, second text, coral, blue and ticks. The same in both modes.
    static let gi = Color(light: 0xF5ECDD, dark: 0xF5ECDD)
    static let gd = Color(light: 0xB5A998, dark: 0xB5A998)
    static let gc = Color(light: 0xF48A6E, dark: 0xF48A6E)
    static let gb = Color(light: 0x9DB6EC, dark: 0x9DB6EC)
    static let gt = Color(light: 0x857A6B, dark: 0x857A6B)
    /// The plate's cut edges and their shade.
    static let pe = Color(light: 0x3E2A10, 0.5, dark: 0xFFEED2, 0.34)
    static let ps = Color(light: 0x3E2A10, 0.26, dark: 0x000000, 0.5)
    /// lip2, kraft and k: in the stylesheet, on no board.
    static let lip2 = Color(light: 0xFDFAF4, 1, dark: 0xFFEED2, 0.24)
    /// The disc's label.
    static let dl = Color(light: 0xEFE8DC, dark: 0xC9BFAF)
    /// Grille holes of a body.
    static let perf = Color(light: 0x3E2A10, 0.46, dark: 0x000000, 0.75)
    static let hole = Color(light: 0x3E2A10, 0.62, dark: 0x080604, 1)
    static let holeLip = Color(light: 0xFDFAF4, 1, dark: 0xFFEED2, 0.16)
    /// An error's text and sign.
    static let warn = Color(light: 0xA93620, dark: 0xF48A6E)
    /// The microphone: its edges, its lit edges, its yoke.
    static let mh = Color(light: 0x3E2A10, 0.55, dark: 0xFFEED2, 0.34)
    static let ml = Color(light: 0xFFFFFF, 0.85, dark: 0xFFEED2, 0.2)
    static let y1 = Color(light: 0x7C6D57, dark: 0x2E2822)
    static let y2 = Color(light: 0xB3A58F, dark: 0x574D43)
    static let y3 = Color(light: 0xD9CEBD, dark: 0x75695C)
    static let y4 = Color(light: 0xF3ECE0, dark: 0x9A8E7F)
    /// The microphone's lamp well and the slot in its base, its lamp off, the screws' slots, and its cable with its light and shade.
    static let micWell = Color(light: 0x1B1713, dark: 0x1B1713)
    static let micLampOff = Color(light: 0x6E6353, dark: 0x6E6353)
    static let micScrewSlot = Color(light: 0x000000, 0.6, dark: 0x000000, 0.6)
    static let micCable = Color(light: 0x17140F, dark: 0x17140F)
    static let micCableLight = Color(light: 0xFFF0D7, 0.25, dark: 0xFFF0D7, 0.25)
    static let micCableShade = Color(light: 0x3E2A10, 0.25, dark: 0x000000, 0.25)
    /// `pair*` and `ticket*`: drawn by no screen since S46, kept while the boards' stylesheet has `.pal` and `.ticket` (tokens.py).
    static let pairPill = Color(light: 0x000000, dark: 0x000000)
    static let pairNotch = Color(light: 0x000000, 0.28, dark: 0x000000, 0.28)
    /// The pairing code's paper and its mark when paired: the same in both modes, so a camera reads the code.
    static let ticketPaper = Color(light: 0xFFFFFF, dark: 0xFFFFFF)
    static let ticketMark = Color(light: 0x17140F, dark: 0x17140F)
    /// A speaker's color, in order of first appearance: on paper and plate, on the display, and on a steel disc.
    private static let inks: [(light: UInt32, dark: UInt32)] = [
        (0x2A5599, 0x8FB1EE), (0x8A4B12, 0xD9A066), (0x1E6E62, 0x6CC2B0), (0x7A3470, 0xD08BC6),
        (0x4F6418, 0xA9C26A), (0x3F4E63, 0x9FB0C8), (0x5B4BA0, 0xB3A4F0), (0x6E5A1E, 0xE0B87A),
    ]
    static let c = inks.map { Color(light: $0.light, dark: $0.dark) }
    static let g = inks.map { Color(light: $0.dark, dark: $0.dark) }
    static let k = inks.map { Color(light: $0.light, dark: $0.light) }

    /// Not custom properties, but the boards' own values: from here on mac/tools/tokens.py names each one's rule.
    static let disabledInk = Color(light: 0x231F1A, 0.46, dark: 0xEFE8DC, 0.46)
    static let disabledEdge = Color(light: 0x231F1A, 0.22, dark: 0xEFE8DC, 0.22)
    /// The big number at rest, and what a file disc has not played yet.
    static let idle = Color(light: 0x8F8474, dark: 0x8F8474)
    /// Flat hover: printed controls, library rows, tabs, names.
    static let hover = Color(light: 0x231F1A, 0.07, dark: 0xEFE8DC, 0.07)
    /// Hover of a word in a track of choices.
    static let hoverTrack = Color(light: 0x231F1A, 0.08, dark: 0xEFE8DC, 0.08)
    /// Pressed, flat: a library row, a tab.
    static let pressRow = Color(light: 0x231F1A, 0.12, dark: 0xEFE8DC, 0.12)
    static let pressTab = Color(light: 0x231F1A, 0.13, dark: 0xEFE8DC, 0.13)
    static let codeFill = Color(light: 0x231F1A, 0.08, dark: 0xEFE8DC, 0.08)
    static let separator = Color(light: 0x231F1A, 0.15, dark: 0xEFE8DC, 0.15)
    /// A library row's progress ring: the track under the part done, in the mark's own color (`.lb-ring .tr`).
    static let ringTrack = 0.28
    static let scrim = Color(light: 0x3E2A10, 0.22, dark: 0x000000, 0.45)
    static let wellFill = Color(light: 0xB1ACA3, dark: 0x1E1B16)
    static let glassLine = Color(light: 0xF5ECDD, 0.16, dark: 0xF5ECDD, 0.16)
    static let trayFill = Color(light: 0x231F1A, 0.04, dark: 0x000000, 0.26)
    /// The disc: groove, pin, a long meeting's ten-minute mark, the label's line.
    static let grooveLine = Color(light: 0xFFF0D7, 0.07, dark: 0xFFF0D7, 0.07)
    static let discPin = Color(light: 0x17140F, dark: 0x17140F)
    static let discMinute = Color(light: 0xF5ECDD, 0.62, dark: 0xF5ECDD, 0.62)
    static let labelLine = Color(light: 0x786446, 0.35, dark: 0x786446, 0.35)
    /// The grille's holes, the call strip's dark dots and a speaker strip's silence.
    static let grilleRim = Color(light: 0xFFF0D7, 0.16, dark: 0xFFF0D7, 0.16)
    static let grilleHole = Color(light: 0x0B0907, dark: 0x0B0907)
    static let stripOff = Color(light: 0x4A4138, dark: 0x4A4138)
    static let laneOff = Color(light: 0xF5ECDD, 0.22, dark: 0xF5ECDD, 0.22)
    /// What of the file's disc is transcribed or played.
    static let discRead = Color(light: 0xEFE8DC, dark: 0xEFE8DC)

    // MARK: Gradients and rims

    /// A key's cap (rest, hover, held), its wall and its rim.
    static let face = Paint(light: .down(at(0xFDFAF4, 0), at(0xF9F4EA, 0.55), at(0xEFE7D9, 1)),
        dark: .down(at(0x5C5247, 0), at(0x4E453B, 0.55), at(0x3F382F, 1)))
    static let faceHover = Paint(light: .down(at(0xFFFFFF, 0), at(0xFFFDF9, 0.55), at(0xF6F0E5, 1)),
        dark: .down(at(0x6B6054, 0), at(0x5C5247, 0.55), at(0x4B4238, 1)))
    static let faceDown = Paint(light: .down(at(0xDFD5C5, 0), at(0xE5DCCE, 0.6), at(0xE8E0D3, 1)),
        dark: .down(at(0x1E1A15, 0), at(0x241F1A, 0.6), at(0x26211C, 1)))
    static let wall = Paint(light: .down(at(0xB3A48D, 0), at(0x8C7B63, 0.6), at(0x85765F, 1)),
        dark: .down(at(0x2A241E, 0), at(0x14100C, 0.6), at(0x0A0806, 1)))
    static let rim = Paint(light: .down(at(rgb(0x3E2A10, 0.64), 0), at(rgb(0x3E2A10, 0.46), 0.55), at(rgb(0x3E2A10, 0.06), 1)),
        dark: .down(at(rgb(0xFFEED2, 0.46), 0), at(rgb(0xFFEED2, 0.34), 0.55), at(rgb(0xFFEED2, 0.34), 1)))
    static let rimDown = Paint(light: .down(at(rgb(0x3E2A10, 0.6), 0), at(rgb(0x3E2A10, 0.48), 1)),
        dark: .down(at(rgb(0xFFEED2, 0.5), 0), at(rgb(0xFFEED2, 0.52), 1)))
    /// Ink key.
    static let inkFace = Paint(light: .down(at(0x453D34, 0), at(0x2B2620, 0.55), at(0x211D18, 1)),
        dark: .down(at(0xFBF5EA, 0), at(0xEFE8DC, 0.55), at(0xDDD3C3, 1)))
    static let inkHover = Paint(light: .down(at(0x524940, 0), at(0x362F28, 0.55), at(0x2B2620, 1)),
        dark: .down(at(0xFFFDF8, 0), at(0xF7F0E4, 0.55), at(0xE8DFD0, 1)))
    static let inkDown = Paint(light: .down(at(0x14110D, 0), at(0x211D18, 1)),
        dark: .down(at(0xB5AA99, 0), at(0xC9BFAF, 1)))
    static let inkWall = Paint(light: .down(at(0x1E1915, 0), at(0x070504, 1)),
        dark: .down(at(0x988B78, 0), at(0x6F6454, 1)))
    static let inkRim = Paint(light: .down(at(0x14110D, 0), at(rgb(0x000000, 0.2), 1)),
        dark: .down(at(rgb(0x3C2A10, 0.2), 0), at(rgb(0x3C2A10, 0.1), 1)))
    /// Coral key.
    static let coFace = Paint(light: .down(at(0xCB4C33, 0), at(0xC2452D, 0.55), at(0xB33A24, 1)),
        dark: .down(at(0xFA9C82, 0), at(0xF48A6E, 0.55), at(0xE67759, 1)))
    static let coHover = Paint(light: .down(at(0xC2452D, 0), at(0xBA3F28, 0.55), at(0xAA3520, 1)),
        dark: .down(at(0xFFAC94, 0), at(0xF99A80, 0.55), at(0xEE8568, 1)))
    static let coDown = Paint(light: .down(at(0x93301C, 0), at(0xA63722, 0.7)),
        dark: .down(at(0xCB6C51, 0), at(0xD8775C, 1)))
    static let coWall = Paint(light: .down(at(0x93311D, 0), at(0x6E2213, 1)),
        dark: .down(at(0xA8543C, 0), at(0x6F3020, 1)))
    static let coRim = Paint(light: .down(at(0x8E301B, 0), at(rgb(0x5C180A, 0.2), 1)),
        dark: .down(at(rgb(0x5A1808, 0.3), 0), at(rgb(0x5A1808, 0.15), 1)))
    /// What lies on top: menus, sheets, alerts. And a body.
    static let overFace = Paint(light: .down(at(0xFFFDF9, 0), at(0xFAF5EC, 1)),
        dark: .down(at(0x3D362E, 0), at(0x352E27, 1)))
    static let bodyFace = Paint(light: .down(at(0xF3ECE0, 0), at(0xE9E1D3, 1)),
        dark: .down(at(0x352F28, 0), at(0x2E2822, 1)))
    /// The display.
    static let glass = Paint(light: .down(at(0x1B1713, 0), at(0x231E19, 1)),
        dark: .down(at(0x080604, 0), at(0x0D0B08, 1)))
    static let slot = Paint(light: .down(at(0x2E261C, 0), at(0x5A4C3A, 1)),
        dark: .down(at(0x050403, 0), at(0x12100C, 1)))
    /// `discInk` is the disc the boards show, in both modes.
    static let disc = Paint(light: .round(at(0x2C261F, 0), at(0x1A1612, 0.7), at(0x211C17, 1)),
        dark: .round(at(0x15120E, 0), at(0x090705, 0.7), at(0x100D0A, 1)))
    static let discInk = Paint(.round(at(0x2C261F, 0), at(0x1A1612, 0.7), at(0x211C17, 1)))
    static let discSheen = Paint(.cone(-28, at(rgb(0xFFF4E1, 0), 0), at(rgb(0xFFF4E1, 0.15), 0.0778), at(rgb(0xFFF4E1, 0), 0.1556), at(rgb(0xFFF4E1, 0), 0.5), at(rgb(0xFFF4E1, 0.07), 0.5778), at(rgb(0xFFF4E1, 0), 0.6556)))
    static let kraft = Paint(light: .down(at(0xDCC9A6, 0), at(0xCFBA94, 1)),
        dark: .down(at(0x5E4E37, 0), at(0x4F412D, 1)))
    /// The microphone's metal: body and post.
    static let mc = Paint(light: .across(at(0x9C8D76, 0), at(0xD8CDBC, 0.09), at(0xFDF9F1, 0.3), at(0xF3ECE0, 0.52), at(0xD6CAB8, 0.8), at(0xA99A83, 1)),
        dark: .across(at(0x37302A, 0), at(0x5A5046, 0.09), at(0x8A7E70, 0.3), at(0x6C6155, 0.52), at(0x4C443B, 0.8), at(0x332D27, 1)))
    static let mt = Paint(light: .across(at(0x75664F, 0), at(0xCFC3B0, 0.24), at(0xEFE7DA, 0.38), at(0xB3A58F, 0.66), at(0x75664F, 1)),
        dark: .across(at(0x2A251F, 0), at(0x5F5549, 0.24), at(0x8A7E70, 0.38), at(0x4A4239, 0.66), at(0x2A251F, 1)))
    /// Edge of what is cut in; the two-line grooves; the shade the paper throws.
    static let openRim = Paint(light: .down(at(rgb(0x3E2A10, 0.5), 0), at(rgb(0x3E2A10, 0.28), 1)),
        dark: .flat(rgb(0xFFEED2, 0.09)))
    static let groove = Paint(light: .down(at(rgb(0x3E2A10, 0.28), 0.5), at(0xFDFAF4, 0.5)),
        dark: .down(at(rgb(0x000000, 0.6), 0.5), at(rgb(0xFFEED2, 0.1), 0.5)))
    static let settingsGroove = Paint(light: .down(at(rgb(0x3E2A10, 0.22), 0.5), at(0xFDFAF4, 0.5)),
        dark: .down(at(rgb(0x000000, 0.55), 0.5), at(rgb(0xFFEED2, 0.1), 0.5)))
    static let cast = Paint(light: .across(at(rgb(0x3E2A10, 0.34), 0), at(rgb(0x3E2A10, 0.12), 0.25), at(rgb(0x3E2A10, 0), 1)),
        dark: .across(at(rgb(0x000000, 0.6), 0), at(rgb(0x000000, 0.25), 0.3125), at(rgb(0x000000, 0), 1)))
    /// The arm on the transcript's disc, on the file's, and its base.
    static let arm = Paint(light: .across(at(0xF3ECE0, 0), at(0xDCD2C1, 1)),
        dark: .across(at(0x5C5247, 0), at(0x453D34, 1)))
    static let deckArm = Paint(light: .across(at(0xDCD2C1, 0), at(0xF3ECE0, 1)),
        dark: .across(at(0x453D34, 0), at(0x5C5247, 1)))
    static let armBase = Paint(light: .down(at(0xF3ECE0, 0), at(0xD9CFBE, 1)),
        dark: .down(at(0x5C5247, 0), at(0x423A31, 1)))
    /// The microphone's plug, the rings round its body, its knobs' caps, the screws of its base.
    static let micPlug = Paint(.across(at(0x0E0C0A, 0), at(0x4C443B, 0.34), at(0x2A251F, 0.6), at(0x0B0908, 1)))
    static let micRing = Paint(light: .down(at(rgb(0x000000, 0.32), 0), at(rgb(0x000000, 0.12), 0.66), at(rgb(0xFFFFFF, 0.85), 0.66)),
        dark: .down(at(rgb(0x000000, 0.32), 0), at(rgb(0x000000, 0.12), 0.66), at(rgb(0xFFEED2, 0.2), 0.66)))
    static let micKnobCap = Paint(light: .down(at(0xFBF6EC, 0), at(0xD3C7B5, 1)), dark: .down(at(0x85796B, 0), at(0x574D43, 1)))
    static let micScrew = Paint(light: .down(at(0x8C7B63, 0), at(0xD8CDBC, 1)), dark: .down(at(0x14110D, 0), at(0x5C5247, 1)))
    /// The disc on the pairing picture's Mac: its label, groove and black, places in parts of the 48 pt disc's corner distance.
    static let ticketTop = Paint(.down(at(rgb(0x000000, 0.34), 0), at(rgb(0x000000, 0), 1)))
    static let pairDisc = Paint(.round(at(0xEFE8DC, 0), at(0xEFE8DC, 7 / 33.9411), at(0x2C261F, 7.5 / 33.9411), at(0x2C261F, 11 / 33.9411), at(0x17140F, 12 / 33.9411)))
    /// The microphone's grille behind its holes, the light and shade over them, its body, its knobs and the nut on its post.
    static let micMesh = Layers(light: [.ellipse(CGSize(width: 1.2, height: 0.9), relative: true, UnitPoint(x: 0.36, y: 0.18), [at(0x564C40, 0), at(0x37302A, 0.42), at(0x241F1A, 0.78)])],
        dark: [.ellipse(CGSize(width: 1.2, height: 0.9), relative: true, UnitPoint(x: 0.36, y: 0.18), [at(0x3B342C, 0), at(0x231F1A, 0.42), at(0x12100D, 0.78)])])
    // Clear in its own color, not black: the same to CSS and SwiftUI, and a snapshot's bitmap does not darken it on the way.
    static let micSheen = Layers([.ellipse(CGSize(width: 60, height: 110), relative: false, UnitPoint(x: 0.31, y: 0.3), [at(rgb(0xFFF4E0, 0.13), 0), at(rgb(0xFFF4E0, 0), 1)]),
        .paint(.across(at(rgb(0x000000, 0.5), 0), at(rgb(0x000000, 0), 0.2), at(rgb(0x000000, 0), 0.76), at(rgb(0x000000, 0.55), 1)))])
    static let micBarrel = Layers(light: [.paint(.down(at(rgb(0x000000, 0.34), 0), at(rgb(0x000000, 0), 0.06))), .paint(.down(at(rgb(0x000000, 0), 0.7), at(rgb(0x000000, 0.2), 1))), .paint(mc.light)],
        dark: [.paint(.down(at(rgb(0x000000, 0.34), 0), at(rgb(0x000000, 0), 0.06))), .paint(.down(at(rgb(0x000000, 0), 0.7), at(rgb(0x000000, 0.2), 1))), .paint(mc.dark)])
    static let micKnob = Layers(light: [.spokes(10, [at(rgb(0x000000, 0.28), 0), at(rgb(0x000000, 0.28), 0.4), at(rgb(0x000000, 0), 0.4), at(rgb(0x000000, 0), 1)]), .paint(.down(at(0xE4DACA, 0), at(0x9C8D76, 1)))],
        dark: [.spokes(10, [at(rgb(0x000000, 0.4), 0), at(rgb(0x000000, 0.4), 0.4), at(rgb(0x000000, 0), 0.4), at(rgb(0x000000, 0), 1)]), .paint(.down(at(0x8A7E70, 0), at(0x4A4239, 1)))])
    static let micNut = Layers(light: [.stripes(4, [at(rgb(0x000000, 0.22), 0), at(rgb(0x000000, 0.22), 0.25), at(rgb(0x000000, 0), 0.25), at(rgb(0x000000, 0), 1)]), .paint(mt.light)],
        dark: [.stripes(4, [at(rgb(0x000000, 0.22), 0), at(rgb(0x000000, 0.22), 0.25), at(rgb(0x000000, 0), 0.25), at(rgb(0x000000, 0), 1)]), .paint(mt.dark)])
    /// The pairing picture's Mac keyboard: its lit front edge, 3 of its 13 pt, over the metal of the microphone's post.
    static let pairKeyboard = Layers(light: [.paint(.down(at(rgb(0xFFFFFF, 0.85), 0), at(rgb(0x000000, 0), 3 / 13))), .paint(mt.light)],
        dark: [.paint(.down(at(rgb(0xFFEED2, 0.2), 0), at(rgb(0x000000, 0), 3 / 13))), .paint(mt.dark)])

    // MARK: Shadows

    /// A cap's light and shade at rest and held; the shadow a key throws; the lit edge under what is cut in.
    static let bevel = Shades(light: [.inset(0, 2, 1, 0, rgb(0xFFFFFF)), .inset(0, -6, 6, -2, s.opacity(0.17)), .inset(4, 0, 5, -4, s.opacity(0.2)), .inset(-4, 0, 5, -4, s.opacity(0.2))],
        dark: [.inset(0, 2, 1, 0, rgb(0xFFEED2, 0.22)), .inset(0, -6, 6, -2, rgb(0x000000, 0.34))])
    static let bevelDown = Shades(light: [.inset(0, 2, 4, 0, s.opacity(0.24))],
        dark: [.inset(0, 2, 4, 0, rgb(0x000000, 0.55))])
    static let ground = Shades(light: [.drop(0, 1, 1, 0, s.opacity(0.38)), .drop(0, 5, 5, 0, s.opacity(0.2))],
        dark: [.drop(0, 1, 1, 0, rgb(0x000000, 0.6)), .drop(0, 5, 5, 0, rgb(0x000000, 0.34))])
    static let groundSunk = Shades(.drop(0, 1, 0, 0, lip))
    static let inkBevel = Shades(light: [.inset(0, 2, 1, 0, rgb(0xFFF0D7, 0.3)), .inset(0, -7, 7, -2, rgb(0x000000, 0.45))],
        dark: [.inset(0, 2, 1, 0, rgb(0xFFFFFF)), .inset(0, -7, 7, -2, rgb(0x3C2A10, 0.28))])
    static let inkBevelDown = Shades(.inset(0, 2, 5, 0, rgb(0x000000, 0.4)))
    static let coBevel = Shades(light: [.inset(0, 2, 1, 0, rgb(0xFFDECE, 0.55)), .inset(0, -7, 7, -2, rgb(0x5A1405, 0.35))],
        dark: [.inset(0, 2, 1, 0, rgb(0xFFEBE1, 0.6)), .inset(0, -7, 7, -2, rgb(0x5A1405, 0.3))])
    static let coBevelDown = Shades(.inset(0, 2, 5, 0, rgb(0x3C0A00, 0.42)))
    /// The chosen row's glyph.
    static let lbk = Shades(light: [.inset(0, 1, 0, 0, rgb(0xFFF0D7, 0.28)), .box(0, 1, 1, 0, s.opacity(0.4))],
        dark: [.inset(0, 1, 0, 0, rgb(0xFFFFFF)), .box(0, 1, 1, 0, rgb(0x000000, 0.6))])
    /// What is cut in.
    static let fieldInset = Shades(.inset(0, 2, 3, 0, s.opacity(0.26)))
    static let editInset = Shades(.inset(0, 2, 3, 0, s.opacity(0.24)))
    static let openInset = Shades(.inset(0, 3, 5, 0, s.opacity(0.2)))
    static let glassInset = Shades(.inset(0, 5, 9, 0, rgb(0x000000, 0.5)))
    /// Faces of what lies on top and of a body, and the shadows they throw. `groundPanel`: on glass.
    static let overBevel = Shades(light: [.inset(0, 2, 1, 0, rgb(0xFDFAF4, 0.9))],
        dark: [.inset(0, 2, 1, 0, rgb(0xFFEED2, 0.09))])
    static let bodyBevel = Shades(.inset(0, 2, 1, 0, lip), .inset(0, -8, 9, -3, s.opacity(0.13)), .inset(5, 0, 6, -5, s.opacity(0.16)), .inset(-5, 0, 6, -5, s.opacity(0.16)))
    static let groundOver = Shades(light: [.drop(0, 2, 2, 0, s.opacity(0.26)), .drop(0, 14, 18, 0, s.opacity(0.24))],
        dark: [.drop(0, 2, 2, 0, rgb(0x000000, 0.5)), .drop(0, 14, 18, 0, rgb(0x000000, 0.45))])
    static let groundBody = Shades(.drop(0, 1, 1, 0, s.opacity(0.4)), .drop(0, 8, 9, 0, s.opacity(0.22)))
    static let groundPanel = Shades(.drop(0, 2, 2, 0, rgb(0x000000, 0.55)), .drop(0, 10, 14, 0, rgb(0x000000, 0.5)))
    /// The disc in its well, and the arm.
    static let wellShade = Shades(.inset(0, 4, 7, 0, rgb(0x000000, 0.5)), .inset(0, 0, 0, 1, pe), .box(0, 1, 0, 0, lip))
    static let discShade = Shades(.inset(0, 1.5, 0, 0, rgb(0xFFF0D7, 0.28)), .inset(0, -2, 1, 0, rgb(0x000000, 0.5)), .inset(0, 0, 0, 1, rgb(0xFFF0D7, 0.08)), .box(0, 2, 3, 0, rgb(0x000000, 0.45)))
    static let armShade = Shades(light: [.inset(0, 0, 0, 0.5, s.opacity(0.5)), .inset(0, 1, 0, 0, rgb(0xFFFFFF, 0.8)), .inset(0, -2, 2, 0, s.opacity(0.2))],
        dark: [.inset(0, 0, 0, 1, rgb(0xFFEED2, 0.28)), .inset(0, -2, 2, 0, rgb(0x000000, 0.35))])
    static let armDrop = Shades(.drop(0, 2, 1.5, 0, rgb(0x000000, 0.45)))
    static let deckArmDrop = Shades(.drop(0, 4, 3, 0, rgb(0x000000, 0.42)))
    static let armBaseShade = Shades(light: [.inset(0, 0, 0, 0.5, s.opacity(0.5)), .inset(0, 1.5, 0, 0, rgb(0xFFFFFF, 0.8)), .inset(0, -2, 2, 0, s.opacity(0.2)), .box(0, 2, 3, 0, s.opacity(0.45))],
        dark: [.inset(0, 0, 0, 1, rgb(0xFFEED2, 0.28)), .inset(0, -2, 2, 0, rgb(0x000000, 0.35)), .box(0, 2, 3, 0, rgb(0x000000, 0.6))])
    /// Edges of the paper, the key row and the sidebar.
    static let paperShade = Shades(.inset(7, 0, 6, -6, ps), .box(0.5, 0, 0, 0, pe))
    static let bedShade = Shades(.box(0, -0.5, 0, 0, pe), .box(0, -2, 4, 0, ps))
    static let sideShade = Shades(.box(0.5, 0, 0, 0, pe))
    static let footShade = Shades(.box(0, -0.5, 0, 0, pe))
    /// The empty library's tray; a tip.
    static let trayShade = Shades(light: [.inset(0, 1, 2, 0, s.opacity(0.28)), .box(0, 1, 0, 0, rgb(0xFDFAF4))],
        dark: [.inset(0, 1, 3, 0, rgb(0x000000, 0.6)), .box(0, 1, 0, 0, rgb(0xFFEED2, 0.16))])
    static let tipShade = Shades(.box(0, 0, 0, 0.5, edge), .box(0, 4, 10, 0, s.opacity(0.26)))
    /// The microphone: the shadow of what rises, and the edges, light and shade of its parts.
    static let micDrop = Shades(.drop(0, 2, 1, 0, s.opacity(0.3)), .drop(0, 20, 18, 0, s.opacity(0.32)))
    static let micHeadShade = Shades(.inset(0, 0, 0, 0.75, mh), .inset(0, 3, 2, 0, ml), .inset(0, -5, 6, 0, s.opacity(0.28)))
    static let micMeshShade = Shades(.box(0, 0, 0, 1, rgb(0x000000, 0.55)), .box(0, 1, 0, 1.5, ml))
    static let micSheenShade = Shades(.inset(0, 9, 14, 0, rgb(0x000000, 0.5)), .inset(0, -4, 8, 0, rgb(0x000000, 0.35)))
    static let micBandShade = Shades(.inset(0, 0, 0, 0.75, mh), .inset(0, 1.5, 0, 0, ml), .inset(0, -3, 3, 0, rgb(0x000000, 0.2)))
    static let micLampShade = Shades(.inset(0, 2, 3, 0, rgb(0x000000, 0.7)), .box(0, 1, 0, 0, ml))
    static let micKnobShade = Shades(.inset(0, 0, 0, 0.75, mh), .box(0, 3, 4, 0, s.opacity(0.4)))
    static let micKnobCapShade = Shades(.inset(0, 0, 0, 0.5, mh), .inset(0, 1.5, 0, 0, ml))
    /// The plug's and the socket's edge.
    static let micEdge = Shades(.inset(0, 0, 0, 0.75, mh))
    static let micNutShade = Shades(.inset(0, 0, 0, 0.75, mh), .inset(0, 1, 0, 0, ml))
    static let micSlotShade = Shades(.inset(0, 3, 5, 0, rgb(0x000000, 0.6)), .box(0, 1, 0, 0, lip))
    static let micScrewShade = Shades(.box(0, 1, 0, 0, lip))
    /// The pairing picture: the phone, its glass, the Mac, its screen, the page and disc on it, its keyboard.
    static let pairPhoneShade = Shades(.inset(0, 0, 0, 0.75, mh), .inset(0, 2, 1, 0, ml), .box(0, 2, 2, 0, s.opacity(0.3)), .box(0, 12, 12, 0, s.opacity(0.28)))
    static let pairGlassShade = Shades(.inset(0, 3, 6, 0, rgb(0x000000, 0.6)))
    static let pairMacShade = Shades(.inset(0, 0, 0, 0.75, mh), .inset(0, 2, 1, 0, ml))
    static let pairScreenShade = Shades(.inset(0, 0, 0, 0.75, rgb(0x000000, 0.5)), .inset(0, 3, 5, 0, s.opacity(0.25)))
    static let pairPageShade = Shades(.box(1, 0, 3, 0, s.opacity(0.35)))
    static let pairDiscShade = Shades(.box(0, 1, 2, 0, s.opacity(0.5)))
    static let pairKeyboardShade = Shades(.inset(0, 0, 0, 0.75, mh), .box(0, 2, 2, 0, s.opacity(0.3)), .box(0, 12, 12, 0, s.opacity(0.28)))
    /// The pairing code's slot and the paper that comes out of it, the slot's shade on the paper's top.
    static let ticketSlotShade = Shades(.box(0, 1, 0, 0, lip))
    static let ticketShade = Shades(.box(0, 2, 3, 0, s.opacity(0.35)), .box(0, 0, 0, 0.5, rgb(0x3E2A10, 0.4)))

    // MARK: Type and edges

    /// Text, and keys, names and labels. The boards ask for a rounded font there; the owner chose SF Pro (2026-11-25).
    static let ui = NSFontDescriptor.SystemDesign.default
    static let rd = ui

    /// In points.
    static let rimWidth = ByMode(light: 0.5, dark: 1.0)
    static let rimDownWidth = 1.0
    static let badWidth = 2.0
    /// The focus ring, in `blue`: its width, and how far outside a key and a field its outer edge lies.
    static let ringWidth = 2.0
    static let ringKey = 4.0
    static let ringField = 3.0
    /// Between the groups of a list: the sidebar's dates, also in search results (`.lb-list .label`'s margin).
    static let groupGap: CGFloat = 4
    /// Above and below a menu's separator, each beside the menu's 1 pt gap (`.sep`).
    static let menuSeparatorGap: CGFloat = 5
    /// Between Settings' sections (`.setw .body2`).
    static let settingsSectionGap: CGFloat = 26
    /// The app icon's fill (`Icon/AppIcon.icon/icon.json`).
    static let iconFill = Color(light: 0xEFE8DC, 1, dark: 0x29241E, 1)
    /// The welcome board's icon tile: its hairline and its shadow.
    static let iconRim = rgb(0x000000, 0.1)
    static let iconShadow = rgb(0x000000, 0.18)

    private static func rgb(_ hex: UInt32, _ alpha: Double = 1) -> Color { Color(nsColor: NSColor(hex: hex).withAlphaComponent(alpha)) }
    private static func at(_ hex: UInt32, _ place: Double) -> Gradient.Stop { at(rgb(hex), place) }
    private static func at(_ color: Color, _ place: Double) -> Gradient.Stop { .init(color: color, location: place) }
}

private extension Color {
    nonisolated init(light: UInt32, _ lightAlpha: Double, dark: UInt32, _ darkAlpha: Double) {
        self.init(nsColor: NSColor(name: nil) { @Sendable appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(hex: dark).withAlphaComponent(darkAlpha)
                : NSColor(hex: light).withAlphaComponent(lightAlpha)
        })
    }
}

/// What differs between the modes in more than a color. `Instrument.rimWidth[colorScheme]`.
nonisolated struct ByMode<Value: Sendable>: Sendable {
    var light, dark: Value

    subscript(scheme: ColorScheme) -> Value { scheme == .dark ? dark : light }
}

/// A gradient in CSS's numbers, one for each mode. A shape fills and strokes with it.
nonisolated struct Paint: ShapeStyle {
    enum Fill {
        case flat(Color)
        /// 180: downwards, 90: to the right.
        case line(Double, [Gradient.Stop])
        /// From the middle of a square to its corners.
        case round([Gradient.Stop])
        /// Clockwise, from so many degrees right of straight up.
        case turn(Double, [Gradient.Stop])

        static func down(_ stops: Gradient.Stop...) -> Fill { .line(180, stops) }
        static func across(_ stops: Gradient.Stop...) -> Fill { .line(90, stops) }
        static func round(_ stops: Gradient.Stop...) -> Fill { .round(stops) }
        static func cone(_ from: Double, _ stops: Gradient.Stop...) -> Fill { .turn(from, stops) }
    }

    var light, dark: Fill

    init(light: Fill, dark: Fill) { (self.light, self.dark) = (light, dark) }
    init(_ both: Fill) { (light, dark) = (both, both) }

    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        switch environment.colorScheme == .dark ? dark : light {
        case .flat(let color): AnyShapeStyle(color)
        case .line(let angle, let stops):
            AnyShapeStyle(LinearGradient(stops: stops, startPoint: angle == 90 ? .leading : .top, endPoint: angle == 90 ? .trailing : .bottom))
        case .round(let stops): AnyShapeStyle(EllipticalGradient(stops: stops, endRadiusFraction: 0.5.squareRoot()))
        case .turn(let from, let stops): AnyShapeStyle(AngularGradient(stops: stops, center: .center, angle: .degrees(from - 90)))
        }
    }
}

/// A picture's fill of several CSS backgrounds, the topmost first; a `Canvas` draws it (`GraphicsContext.fill(_:with:in:)`).
nonisolated struct Layers: Sendable {
    enum Layer: Sendable {
        case paint(Paint.Fill)
        /// radial-gradient(w h at x y): the radii in parts of the box where `relative`, else in points; the middle in parts of the box.
        case ellipse(CGSize, relative: Bool, UnitPoint, [Gradient.Stop])
        /// repeating-linear-gradient(90deg, …), so many points a period, the stops in parts of it.
        case stripes(CGFloat, [Gradient.Stop])
        /// repeating-conic-gradient(…), so many degrees a period, the stops in parts of it.
        case spokes(Double, [Gradient.Stop])
    }

    var light, dark: [Layer]

    init(light: [Layer], dark: [Layer]) { (self.light, self.dark) = (light, dark) }
    init(_ both: [Layer]) { (light, dark) = (both, both) }
    init(_ paint: Paint) { (light, dark) = ([.paint(paint.light)], [.paint(paint.dark)]) }
}

/// One of CSS's shadows, in its own numbers.
nonisolated struct Shade: Sendable {
    /// A box's shadow outside it, inside it, or a drop-shadow (of everything in a layer, and with no spread).
    enum Kind: String { case box, inset, drop }

    var kind: Kind
    var x, y, blur, spread: CGFloat
    var color: Color
    /// SwiftUI's radius for the same blur.
    var radius: CGFloat { kind == .drop ? blur : blur / 2 }

    static func box(_ x: CGFloat, _ y: CGFloat, _ blur: CGFloat, _ spread: CGFloat, _ color: Color) -> Shade {
        .init(kind: .box, x: x, y: y, blur: blur, spread: spread, color: color)
    }
    static func inset(_ x: CGFloat, _ y: CGFloat, _ blur: CGFloat, _ spread: CGFloat, _ color: Color) -> Shade {
        .init(kind: .inset, x: x, y: y, blur: blur, spread: spread, color: color)
    }
    static func drop(_ x: CGFloat, _ y: CGFloat, _ blur: CGFloat, _ spread: CGFloat, _ color: Color) -> Shade {
        .init(kind: .drop, x: x, y: y, blur: blur, spread: spread, color: color)
    }
}

/// A part's shadows, the topmost first, as in CSS.
typealias Shades = ByMode<[Shade]>

extension Shades {
    nonisolated init(_ both: Shade...) { (light, dark) = (both, both) }
}

/// A move of the Instrument (SPEC.md "Motion").
nonisolated struct Move: Sendable {
    var ms: Double
    var delay = 0.0
    var curve = MotionCurve.out
    /// A fade that stays with Reduce Motion. Every other move then happens at once, and a loop stands still.
    var stays = false
    var loops = false

    func animation(reduceMotion: Bool) -> Animation? {
        guard stays || !reduceMotion else { return nil }
        let (x1, y1, x2, y2) = curve.controls
        let once = Animation.timingCurve(x1, y1, x2, y2, duration: ms / 1000).delay(delay / 1000)
        return loops ? once.repeatForever(autoreverses: false) : once
    }

    static let keyDown = Move(ms: 70)
    static let keyUp = Move(ms: 150)
    /// A latch's three dots, and the speaker's who talks now.
    static let lamp = Move(ms: 150)
    /// The microphone, up on its post.
    static let rise = Move(ms: 350, curve: .travel)
    static let arm = Move(ms: 350, curve: .travel)
    /// The microphone or the file's disc, in place of the other.
    static let drawingIn = Move(ms: 200, stays: true)
    static let discGrow = Move(ms: 450, curve: .smoothstep)
    /// The file's settings, up and in; with Transcribe their printed choices, in.
    static let panelIn = Move(ms: 240, delay: 90)
    static let printIn = Move(ms: 240)
    /// The disc and the playheads follow the time.
    static let follow = Move(ms: 250, curve: .linear)
    static let paperIn = Move(ms: 260)
    static let textIn = Move(ms: 260, stays: true)
    static let machineIn = Move(ms: 260, delay: 60)
    /// The paper's width and the disc's place, when Speakers is pressed.
    static let speakers = Move(ms: 220)
    /// Summarizing in the library. `dashes`: the pairing picture's lines, on no screen since S46 (as `pair*`).
    static let spin = Move(ms: 1400, curve: .linear, loops: true)
    static let dashes = Move(ms: 1200, curve: .linear, loops: true)
    /// One drawing of the waves, the grille and the strip, in ms.
    static let frame = 42.0
}

extension View {
    /// Comes in by this move when it appears with `on`: from `x`, `y` to its place, faded in if `fades`. Snapshots stop it at `\.frozenAt`.
    func arriving(_ move: Move, x: CGFloat = 0, y: CGFloat = 0, fades: Bool = false, on: Bool = true) -> some View {
        modifier(Arrival(move: move, x: x, y: y, fades: fades, on: on))
    }
}

/// The offsets and opacity of a part that comes in, never its layout (SPEC.md "Motion").
private struct Arrival: ViewModifier {
    let move: Move
    let x: CGFloat
    let y: CGFloat
    let fades: Bool
    @Environment(\.frozenAt) private var frozenAt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Taken when the part appears, so a later change of `on` moves nothing.
    @State private var came: Bool

    init(move: Move, x: CGFloat, y: CGFloat, fades: Bool, on: Bool) {
        (self.move, self.x, self.y, self.fades) = (move, x, y, fades)
        _came = State(initialValue: !on)
    }

    func body(content: Content) -> some View {
        let done = came || (reduceMotion && !move.stays) ? 1
            : frozenAt.map { move.curve.progress(at: $0, duration: move.ms, delay: move.delay) } ?? 0
        content
            .offset(x: x * (1 - done), y: y * (1 - done))
            .opacity(fades ? done : 1)
            .onAppear {
                guard !came, frozenAt == nil else { return }
                withAnimation(move.animation(reduceMotion: reduceMotion)) { came = true }
            }
    }
}

/// How a board sets a text, in CSS's numbers.
struct TypeStyle: Hashable {
    var size: CGFloat
    /// The line height, in points.
    var line: CGFloat
    /// CSS's number. SwiftUI's own weights are others (medium 510, semibold 590, light 274), and set a text up to 1.4 pt wider or narrower.
    var weight = 400
    /// SF Mono, for commands. Everything else is SF Pro.
    var mono = false
    var tracking: CGFloat = 0
    /// Digits of one width, for times and numbers that change in place.
    var tabular = false
    /// The size the letters are cut for, where a picture draws a text smaller than its board's: SF Pro's spacing changes with the size.
    var optical: CGFloat?

    /// From `lineHeight(.exact)`'s baseline, `size` under the line's top, to CSS's: SF Pro's ascent (0.9668 of
    /// the size) under half of what the line leaves of their height (1.1777).
    var drop: CGFloat { (line - 1.1777 * size) / 2 + 0.9668 * size - size }

    var font: Font {
        if let font = Self.fonts[self] { return font }
        var font = Font(nsFont)
        if tabular { font = font.monospacedDigit() }
        Self.fonts[self] = font
        return font
    }

    /// AppKit's font, for a text view; without `tabular`.
    var nsFont: NSFont {
        if let font = Self.nsFonts[self] { return font }
        let system = NSFont.systemFont(ofSize: size).fontDescriptor
        var exact = CTFontDescriptorCreateCopyWithVariation(system.withDesign(mono ? .monospaced : Instrument.ui) ?? system, Self.wght as CFNumber, CGFloat(weight))
        if let optical { exact = CTFontDescriptorCreateCopyWithAttributes(exact, [kCTFontOpticalSizeAttribute: optical] as CFDictionary) }
        let font = CTFontCreateWithFontDescriptor(exact, size, nil)
        Self.nsFonts[self] = font
        return font
    }

    /// A text asks for its font each time it is drawn, and making one takes 17 µs, a lookup 0.06 (measured).
    private static var fonts: [TypeStyle: Font] = [:]
    /// A turn's text view asks each update; making one reads the font file (measured in S30's speed run).
    private static var nsFonts: [TypeStyle: NSFont] = [:]

    /// The weight axis of a variable font: "wght".
    static let wght = 0x7767_6874

    private static func ui(_ size: CGFloat, _ line: CGFloat, _ weight: Int = 400, _ tracking: CGFloat = 0, digits: Bool = false) -> TypeStyle {
        TypeStyle(size: size, line: line, weight: weight, tracking: tracking, tabular: digits)
    }
}

/// Every text role of the boards. `digits`: the same role with digits of one width.
extension TypeStyle {
    // Titles and numbers
    static let title = ui(32, 38, 600, -0.32)
    static let titleTape = ui(20, 28, 600, -0.32)
    static let displayTitle = ui(28, 34, 600, -0.28)
    static let panelTitle = ui(20, 26, 600)
    static let bodyTitle = ui(17, 22, 600)
    static let bodyTitleCount = ui(17, 22, 500)
    static let emptyTitle = ui(15, 20, 600)
    /// The time on the display, which is so wide (SPEC.md "Window sizes").
    static func number(display width: CGFloat) -> TypeStyle {
        let size = (176 * width / 736).rounded()
        return ui(size, (170 * width / 736).rounded(), 300, -0.04 * size, digits: true)
    }
    static let sheetNumber = ui(96, 96, 300, -3.36, digits: true)
    static let dropTitle = ui(64, 72, 300, -1.92)
    static let machineNumber = ui(44, 46, 300, -1.32, digits: true)
    // Keys and printed words
    static let key = ui(13, 18, 500)
    static let keyDigits = ui(13, 18, 500, digits: true)
    static let keyLarge = ui(15, 20, 600)
    static let keyOn = ui(13, 18, 600, digits: true)
    static let keySmallWindow = ui(13, 36, 500)
    static let menuTape = ui(12, 18, 500)
    static let printed = ui(15, 22, 500)
    static let printedSmallWindow = ui(13, 22, 500)
    static let time = ui(11, 16)
    static let share = ui(12, 16, digits: true)
    // Labels and names
    static let label = ui(13, 18, 600)
    static let group = ui(12, 16, 600)
    static let new = ui(11, 16, 600)
    static let tape = ui(12, 17, 600)
    static let tapeKept = ui(12, 16, 500)
    static let tapeKey = ui(12, 22, 600)
    static let fileKind = ui(13, 16, 600)
    static let fileCount = ui(13, 24, 600)
    // Text
    static let body = ui(13, 18)
    static let bodyDigits = ui(13, 18, digits: true)
    static let said = ui(15, 24)
    static let summary = ui(15, 25)
    /// Onboarding's line: on no board since S46 deleted the iPhone boards, so out of `Boards.styles` until S48 draws it.
    static let lead = ui(14, 20)
    static let note = ui(12, 16)
    static let sheetNote = ui(13, 16)
    static let caption = ui(11, 15)
    static let fileName = ui(12, 18, 500)
    static let code = TypeStyle(size: 12, line: 18, mono: true)
    static let row = ui(13, 17)
    static let rowChosen = ui(13, 17, 600)
    static let rowFound = ui(13, 17, 700)
    static let rowDetail = ui(11, 15, digits: true)
    static let rowDetailFound = ui(11, 15, 700, digits: true)
    /// A long meeting's ruler: its ten minutes.
    static let minute = ui(10, 12, 500, digits: true)
}

/// A text as a board sets it. Use it for every text of the Instrument, so that the layout file knows it (`board.sh`).
struct Typeset: View {
    let text: String
    let style: TypeStyle
    let color: Color

    init(_ text: String, _ style: TypeStyle, _ color: Color) {
        self.text = text
        self.style = style
        self.color = color
    }

    var body: some View {
        Text(text).typeset(text, style, color)
    }
}

extension View {
    /// For what is not a plain `Text` (a field, a text of several styles). `text`: what it shows.
    func typeset(_ text: String, _ style: TypeStyle, _ color: Color) -> some View {
        lineHeight(.exact(points: style.line))
            // The frame is as high as its lines; only the text in it moves.
            .padding(.top, style.drop)
            .padding(.bottom, -style.drop)
            .modifier(TextProbeModifier(text: text, line: style.line, tracking: style.tracking, color: color))
            .font(style.font)
            .tracking(style.tracking)
            .foregroundStyle(color)
    }

    /// Which window's layout file the texts inside go to: "" is the main window's.
    func probeWindow(_ name: String) -> some View {
        environment(\.probeWindow, name)
    }
}

extension EnvironmentValues {
    @Entry var probeWindow = ""
    /// Snapshot mode's APP_SNAPSHOT_AT: every move stands so many ms after the press that starts it. Nil: moves play.
    /// A kind that moves draws `MotionCurve.progress(at:duration:delay:)` of it.
    @Entry var frozenAt = GridProbes.enabled ? ProcessInfo.processInfo.environment["APP_SNAPSHOT_AT"].flatMap(Double.init) : nil
}

/// Inside the font's modifiers, so it sees the font and the place the text really gets.
private struct TextProbeModifier: ViewModifier {
    let text: String
    let line: CGFloat
    let tracking: CGFloat
    let color: Color

    func body(content: Content) -> some View {
        if GridProbes.enabled {
            content.modifier(Recorder(text: text, line: line, tracking: tracking, color: color))
        } else {
            content
        }
    }

    private struct Recorder: ViewModifier {
        let text: String
        let line: CGFloat
        let tracking: CGFloat
        let color: Color
        @Environment(\.self) private var environment
        @State private var frame: CGRect?
        @State private var owner = UUID()
        /// A row the lazy stack dropped can still report its frame after it left: that frame must not stay in the layout file.
        @State private var gone = false

        func body(content: Content) -> some View {
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
                .onChange(of: probe, initial: true) { _, probe in if !gone { GridProbes.shared.texts[owner] = probe } }
                .onAppear { (gone, GridProbes.shared.texts[owner]) = (false, probe) }
                .onDisappear { (gone, GridProbes.shared.texts[owner]) = (true, nil) }
        }

        private var probe: GridProbes.TextProbe? {
            guard let frame else { return nil }
            let font = (environment.font ?? .body).resolve(in: environment.fontResolutionContext)
            let ink = color.resolve(in: environment)
            let name = CTFontCopyPostScriptName(font.ctFont) as String
            // A font leaves an axis out where it has its default, and wght's is 400.
            let axes = CTFontCopyVariation(font.ctFont) as? [Int: Double] ?? [:]
            let features = CTFontCopyFeatureSettings(font.ctFont) as? [[CFString: Any]] ?? []
            return .init(text: text, x: frame.minX, y: frame.minY, width: frame.width, height: frame.height,
                         size: font.pointSize, line: line, weight: Int((axes[TypeStyle.wght] ?? 400).rounded()),
                         design: name.contains("Rounded") ? "rounded" : name.contains("Mono") ? "mono" : "default",
                         tracking: tracking,
                         tabular: features.contains { $0[kCTFontFeatureTypeIdentifierKey] as? Int == kNumberSpacingType },
                         color: [ink.red, ink.green, ink.blue].map { (Double($0) * 255).rounded() } + [(Double(ink.opacity) * 1000).rounded() / 1000],
                         window: environment.probeWindow)
        }
    }
}
