// grid: boards
import CoreText
import SwiftUI
import TranscribeKit

/// The Instrument's tokens, with the boards' names and values (docs/design/instrument/SPEC.md "Tokens"). Views take colors, fills and
/// shadows only from here. mac/tools/board.sh compares every one with the boards (tokens.py).
enum Instrument {
    // MARK: Colors

    /// The window: what everything stands on or is cut into.
    static let plate = Color(light: 0xE7E9ED, dark: 0x121318)
    static let ink = Color(light: 0x22201B, dark: 0xECE8E2)
    /// Secondary text, labels, quiet glyphs.
    static let ink2 = Color(light: 0x5B5853, dark: 0xB2AEA9)
    /// A word in a track that is not chosen.
    static let quiet = Color(light: 0x5B5853, dark: 0xD6D2CD)
    /// Paper and fields.
    static let sheet = Color(light: 0xFBFCFE, dark: 0x191A1F)
    static let blue = Color(light: 0x3A5BA0, dark: 0x9DB6EC)
    /// Behind the playing turn.
    static let hi = Color(light: 0xFBE3C4, dark: 0x5E4227)
    /// Find in Transcript, on no board yet: behind every match, behind the current one, and the current one's flash as the page lands.
    static let found = Color(light: 0xF7E39C, dark: 0x6B5A14)
    static let foundNow = Color(light: 0xF2BE57, dark: 0xF2BE57)
    static let foundFlash = Color(light: 0xEE9F2C, dark: 0xFFD27A)
    /// The current match's words, on `foundNow`.
    static let foundInk = Color(light: 0x22201B, dark: 0x22201B)
    static let one = Color(light: 0x2A5599, dark: 0x8FB1EE)
    static let two = Color(light: 0x8A4B12, dark: 0xD9A066)
    /// What a shadow is made of.
    static let s = Color(light: 0x2D2F32, dark: 0x000000)
    /// The lit edge under what is cut in.
    static let lip = Color(light: 0xF9FAFC, 1, dark: 0xF3EFE9, 0.1)
    static let line = Color(light: 0xCED0D4, dark: 0x1C1D23)
    /// Edges that must reach 3:1.
    static let edge = Color(light: 0x696B6F, dark: 0x9E9B96)
    static let lampOff = Color(light: 0x7E8084, dark: 0x928F8B)
    /// Coral: live only.
    static let lamp = Color(light: 0xC2452D, dark: 0xF48A6E)
    /// Green: a lamp that says granted or ready (Allowed, a model that is ready). Never live. The same LED as `lamp`, at its contrast.
    static let ready = Color(light: 0x218041, dark: 0x69C27E)
    // Onboarding V5's bar and step dots (`V5-*`).
    /// The bar's line, the boards' `--line`: `line` in light mode, lighter in dark, so it shows on the window's plate.
    static let barLine = Color(light: 0xCED0D4, dark: 0x2A2B31)
    /// The light under an engraved line, `--engr`.
    static let engraved = Color(light: 0xFFFFFF, 0.7, dark: 0x000000, 0.5)
    /// A step to come, `--off`, and the shade cut into every dot, `--offE`.
    static let dotOff = Color(light: 0xC9CBD0, dark: 0x2A2B31)
    static let dotShade = Color(light: 0x000000, 0.18, dark: 0x000000, 0.6)
    /// The haze that runs along a download's lit ticks (`RunningHaze`): the sheet, at 70 %.
    static let haze = Color(light: 0xFBFCFE, 0.7, dark: 0x191A1F, 0.7)
    static let tick = Color(light: 0x7E8084, dark: 0x73747A)
    static let tickLip = Color(light: 0xF6F7FA, 1, dark: 0x000000, 0.55)
    static let track = Color(light: 0xBDBFC3, dark: 0x303136)
    static let onInk = Color(light: 0xFBFCFE, dark: 0x08080C)
    static let onCo = Color(light: 0xFFFFFF, dark: 0x08080C)
    /// Behind an open menu: nothing.
    static let veil = Color.clear
    /// On glass: text, second text, coral, blue and ticks. The same in both modes.
    static let gi = Color(light: 0xEBEDF1, dark: 0xEBEDF1)
    static let gd = Color(light: 0xA9ABAF, dark: 0xA9ABAF)
    static let gc = Color(light: 0xF48A6E, dark: 0xF48A6E)
    static let gb = Color(light: 0x9DB6EC, dark: 0x9DB6EC)
    static let gt = Color(light: 0x7A7C7F, dark: 0x7A7C7F)
    /// The plate's cut edges and their shade.
    static let pe = Color(light: 0x2D2F32, 0.5, dark: 0xF3EFE9, 0.34)
    static let ps = Color(light: 0x2D2F32, 0.26, dark: 0x000000, 0.5)
    /// lip2, kraft and k: in the stylesheet, on no board.
    static let lip2 = Color(light: 0xF9FAFC, 1, dark: 0xF3EFE9, 0.24)
    /// The disc's label.
    static let dl = Color(light: 0xE7E9ED, dark: 0xC3BFBA)
    /// Grille holes of a body.
    static let perf = Color(light: 0x2D2F32, 0.46, dark: 0x000000, 0.75)
    static let hole = Color(light: 0x2D2F32, 0.62, dark: 0x020203, 1)
    static let holeLip = Color(light: 0xF9FAFC, 1, dark: 0xF3EFE9, 0.16)
    /// An error's text and sign.
    static let warn = Color(light: 0xA93620, dark: 0xF48A6E)
    /// The microphone: its edges, its lit edges, its yoke.
    static let mh = Color(light: 0x2D2F32, 0.55, dark: 0xF3EFE9, 0.34)
    static let ml = Color(light: 0xFFFFFF, 0.85, dark: 0xF3EFE9, 0.2)
    static let y1 = Color(light: 0x6E6F73, dark: 0x15161B)
    static let y2 = Color(light: 0xA5A7AB, dark: 0x2D2E34)
    static let y3 = Color(light: 0xCED0D4, dark: 0x3F4046)
    static let y4 = Color(light: 0xEBEDF1, dark: 0x7E7C7B)
    /// The microphone's lamp well and the slot in its base, its lamp off, the screws' slots, and its cable with its light and shade.
    static let micWell = Color(light: 0x171819, dark: 0x171819)
    static let micLampOff = Color(light: 0x636568, dark: 0x636568)
    static let micScrewSlot = Color(light: 0x000000, 0.6, dark: 0x000000, 0.6)
    static let micCable = Color(light: 0x141416, dark: 0x141416)
    static let micCableLight = Color(light: 0xF0F2F6, 0.25, dark: 0xF0F2F6, 0.25)
    static let micCableShade = Color(light: 0x2D2F32, 0.25, dark: 0x000000, 0.25)
    /// `pair*` and `ticket*`: drawn by no screen since S46, kept while the boards' stylesheet has `.pal` and `.ticket` (tokens.py).
    static let pairPill = Color(light: 0x000000, dark: 0x000000)
    static let pairNotch = Color(light: 0x000000, 0.28, dark: 0x000000, 0.28)
    /// The pairing code's paper and its mark when paired: the same in both modes, so a camera reads the code.
    static let ticketPaper = Color(light: 0xFFFFFF, dark: 0xFFFFFF)
    static let ticketMark = Color(light: 0x141416, dark: 0x141416)
    /// A speaker's color, in order of first appearance: on paper and plate, on the display, and on a steel disc.
    private static let inks: [(light: UInt32, dark: UInt32)] = [
        (0x2A5599, 0x8FB1EE), (0x8A4B12, 0xD9A066), (0x1E6E62, 0x6CC2B0), (0x7A3470, 0xD08BC6),
        (0x4F6418, 0xA9C26A), (0x3F4E63, 0x9FB0C8), (0x5B4BA0, 0xB3A4F0), (0x6E5A1E, 0xE0B87A),
    ]
    static let c = inks.map { Color(light: $0.light, dark: $0.dark) }
    static let g = inks.map { Color(light: $0.dark, dark: $0.dark) }
    static let k = inks.map { Color(light: $0.light, dark: $0.light) }

    /// Not custom properties, but the boards' own values: from here on mac/tools/tokens.py names each one's rule.
    static let disabledInk = Color(light: 0x22201B, 0.46, dark: 0xECE8E2, 0.46)
    static let disabledEdge = Color(light: 0x22201B, 0.22, dark: 0xECE8E2, 0.22)
    /// What a disabled part keeps of itself where it has its own colors, as `disabledInk` of the ink (`.key:disabled .dots i`).
    static let disabledOpacity = 0.46
    /// A menu's lit line and a drop target in it: the board's 14, drawn continuous.
    static let litLine: CGFloat = 14 / 1.528
    /// The hot spot of a lamp's LED.
    static let ledShine = Color.white.opacity(0.4)
    /// The big number at rest, and what a file disc has not played yet.
    static let idle = Color(light: 0x848689, dark: 0x848689)
    /// Flat hover: printed controls, library rows, tabs, names.
    static let hover = Color(light: 0x22201B, 0.07, dark: 0xECE8E2, 0.07)
    /// Hover of a word in a track of choices.
    static let hoverTrack = Color(light: 0x22201B, 0.08, dark: 0xECE8E2, 0.08)
    /// Pressed, flat: a library row, a tab.
    static let pressRow = Color(light: 0x22201B, 0.12, dark: 0xECE8E2, 0.12)
    static let pressTab = Color(light: 0x22201B, 0.13, dark: 0xECE8E2, 0.13)
    static let codeFill = Color(light: 0x22201B, 0.08, dark: 0xECE8E2, 0.08)
    static let separator = Color(light: 0x22201B, 0.15, dark: 0xECE8E2, 0.15)
    /// A library row's progress ring: the track under the part done, in the mark's own color (`.lb-ring .tr`).
    static let ringTrack = 0.28
    static let scrim = Color(light: 0x2D2F32, 0.22, dark: 0x000000, 0.45)
    static let wellFill = Color(light: 0xABACAF, dark: 0x0D0E12)
    static let glassLine = Color(light: 0xEBEDF1, 0.16, dark: 0xEBEDF1, 0.16)
    static let trayFill = Color(light: 0x22201B, 0.04, dark: 0x000000, 0.26)
    /// The disc: groove, pin, a long meeting's ten-minute mark, the label's line.
    static let grooveLine = Color(light: 0xF0F2F6, 0.07, dark: 0xF0F2F6, 0.07)
    static let discPin = Color(light: 0x141416, dark: 0x141416)
    static let discMinute = Color(light: 0xEBEDF1, 0.62, dark: 0xEBEDF1, 0.62)
    static let labelLine = Color(light: 0x786446, 0.35, dark: 0x786446, 0.35)
    /// The grille's holes, the call strip's dark dots and a speaker strip's silence.
    static let grilleRim = Color(light: 0xF0F2F6, 0.16, dark: 0xF0F2F6, 0.16)
    static let grilleHole = Color(light: 0x09090A, dark: 0x09090A)
    /// The display's perforated plate (`Plate`): its holes, their light lip, and the cool light from the top.
    static let plateHole = Color(light: 0x020203, 0.85, dark: 0x020203, 0.85)
    static let plateLip = Color(light: 0xE8ECF4, 0.07, dark: 0xE8ECF4, 0.07)
    static let plateLight = Color(light: 0xB4C3DC, 0.15, dark: 0xB4C3DC, 0.15)
    /// The light seen through a lit hole, measured on the launch film's microphone (6.7-6.9 s): its coral ring held, its pale core
    /// at the peak, and the bloom round it in the film's `CORAL` (how much of it: `Grille.Haze`). The same in both modes: the head is dark.
    static let grilleEdge = Color(light: 0xF4A08C, dark: 0xF4A08C)
    static let grilleCore = Color(light: 0xFFCFAB, dark: 0xFFCFAB)
    static let grilleGlow = Color(light: 0xF48A6E, dark: 0xF48A6E)
    /// The pale core of the display plate's lit holes, measured on the launch film's talking wave (6.7 s, the microphone's; 9 s, the
    /// call's): a whiter coral than the grille's, and the call's blue core. Their rings are `grilleEdge` and `gb`.
    static let plateCore = Color(light: 0xFFE6CF, dark: 0xFFE6CF)
    static let callCore = Color(light: 0xB9CBF2, dark: 0xB9CBF2)
    /// The display's "● Recording" LED, as the launch film's: its pale core, and its coral glow near and far.
    static let ledCore = Color(light: 0xFFE6CF, dark: 0xFFE6CF)
    static let ledGlow = Color(light: 0xF48A6E, 0.42, dark: 0xF48A6E, 0.42)
    static let ledGlowFar = Color(light: 0xF48A6E, 0.16, dark: 0xF48A6E, 0.16)
    /// The display's white blooming a little round its time and "Recording", as the film's lit words do, and how far.
    static let displayBloom = Color(light: 0xEBEDF1, 0.3, dark: 0xEBEDF1, 0.3)
    static let numberBloom: CGFloat = 5, wordBloom: CGFloat = 4
    static let stripOff = Color(light: 0x414346, dark: 0x414346)
    static let laneOff = Color(light: 0xEBEDF1, 0.22, dark: 0xEBEDF1, 0.22)
    /// What of the file's disc is transcribed or played.
    static let discRead = Color(light: 0xE7E9ED, dark: 0xE7E9ED)

    // MARK: Gradients and rims

    /// A key's cap (rest, hover, held), its wall and its rim.
    static let face = Paint(light: .down(at(0xF9FAFC, 0), at(0xF3F4F8, 0.55), at(0xE6E8EC, 1)),
        dark: .down(at(0x303137, 0), at(0x28292E, 0.55), at(0x1F2025, 1)))
    static let faceHover = Paint(light: .down(at(0xFFFFFF, 0), at(0xFCFDFF, 0.55), at(0xEFF1F5, 1)),
        dark: .down(at(0x3A3B40, 0), at(0x303137, 0.55), at(0x26272C, 1)))
    static let faceDown = Paint(light: .down(at(0xD4D6DA, 0), at(0xDBDDE1, 0.6), at(0xDFE1E5, 1)),
        dark: .down(at(0x0C0C11, 0), at(0x0F1014, 0.6), at(0x101116, 1)))
    static let wall = Paint(light: .down(at(0xA4A6AA, 0), at(0x7C7E81, 0.6), at(0x77787C, 1)),
        dark: .down(at(0x121318, 0), at(0x060609, 0.6), at(0x030304, 1)))
    static let rim = Paint(light: .down(at(rgb(0x2D2F32, 0.64), 0), at(rgb(0x2D2F32, 0.46), 0.55), at(rgb(0x2D2F32, 0.06), 1)),
        dark: .down(at(rgb(0xF3EFE9, 0.46), 0), at(rgb(0xF3EFE9, 0.34), 0.55), at(rgb(0xF3EFE9, 0.34), 1)))
    static let rimDown = Paint(light: .down(at(rgb(0x2D2F32, 0.6), 0), at(rgb(0x2D2F32, 0.48), 1)),
        dark: .down(at(rgb(0xF3EFE9, 0.5), 0), at(rgb(0xF3EFE9, 0.52), 1)))
    /// Ink key.
    static let inkFace = Paint(light: .down(at(0x3D3E42, 0), at(0x262729, 0.55), at(0x1D1E20, 1)),
        dark: .down(at(0xF9F5EF, 0), at(0xECE8E2, 0.55), at(0xD7D3CE, 1)))
    static let inkHover = Paint(light: .down(at(0x494B4E, 0), at(0x2F3033, 0.55), at(0x262729, 1)),
        dark: .down(at(0xFFFDF6, 0), at(0xF4F0EA, 0.55), at(0xE3DFDA, 1)))
    static let inkDown = Paint(light: .down(at(0x111213, 0), at(0x1D1E20, 1)),
        dark: .down(at(0xAFABA6, 0), at(0xC3BFBA, 1)))
    static let inkWall = Paint(light: .down(at(0x191A1C, 0), at(0x070504, 1)),
        dark: .down(at(0x767575, 0), at(0x3C3D43, 1)))
    static let inkRim = Paint(light: .down(at(0x111213, 0), at(rgb(0x000000, 0.2), 1)),
        dark: .down(at(rgb(0x18191E, 0.2), 0), at(rgb(0x18191E, 0.1), 1)))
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
    static let overFace = Paint(light: .down(at(0xFCFDFF, 0), at(0xF4F6F9, 1)),
        dark: .down(at(0x1E1F24, 0), at(0x19191F, 1)))
    static let bodyFace = Paint(light: .down(at(0xEBEDF1, 0), at(0xE0E2E6, 1)),
        dark: .down(at(0x191A1F, 0), at(0x15161B, 1)))
    /// The display.
    static let glass = Paint(light: .down(at(0x171819, 0), at(0x1E1F21, 1)),
        dark: .down(at(0x020203, 0), at(0x040406, 1)))
    static let slot = Paint(light: .down(at(0x26272B, 0), at(0x4D4F52, 1)),
        dark: .down(at(0x010102, 0), at(0x060609, 1)))
    /// `discInk` is the disc the boards show, in both modes.
    static let disc = Paint(light: .round(at(0x26272A, 0), at(0x161718, 0.7), at(0x1C1D1F, 1)),
        dark: .round(at(0x07070B, 0), at(0x020204, 0.7), at(0x050507, 1)))
    static let discInk = Paint(.round(at(0x26272A, 0), at(0x161718, 0.7), at(0x1C1D1F, 1)))
    static let discSheen = Paint(.cone(-28, at(rgb(0xF3F5FA, 0), 0), at(rgb(0xF3F5FA, 0.15), 0.0778), at(rgb(0xF3F5FA, 0), 0.1556), at(rgb(0xF3F5FA, 0), 0.5), at(rgb(0xF3F5FA, 0.07), 0.5778), at(rgb(0xF3F5FA, 0), 0.6556)))
    static let kraft = Paint(light: .down(at(0xDCC9A6, 0), at(0xCFBA94, 1)),
        dark: .down(at(0x2E2F35, 0), at(0x26272C, 1)))
    /// The microphone's metal: body and post.
    static let mc = Paint(light: .across(at(0x8D8F93, 0), at(0xCDCFD3, 0.09), at(0xF8F9FC, 0.3), at(0xEBEDF1, 0.52), at(0xCACCD0, 0.8), at(0x9A9CA0, 1)),
        dark: .across(at(0x1A1B20, 0), at(0x2F3036, 0.09), at(0x58585C, 0.3), at(0x3A3B41, 0.52), at(0x27282D, 0.8), at(0x18191E, 1)))
    static let mt = Paint(light: .across(at(0x67686C, 0), at(0xC3C5C9, 0.24), at(0xE6E8EC, 0.38), at(0xA5A7AB, 0.66), at(0x67686C, 1)),
        dark: .across(at(0x131418, 0), at(0x323339, 0.24), at(0x58585C, 0.38), at(0x26272C, 0.66), at(0x131418, 1)))
    /// Edge of what is cut in; the two-line grooves; the shade the paper throws.
    static let openRim = Paint(light: .down(at(rgb(0x2D2F32, 0.5), 0), at(rgb(0x2D2F32, 0.28), 1)),
        dark: .flat(rgb(0xF3EFE9, 0.09)))
    static let groove = Paint(light: .down(at(rgb(0x2D2F32, 0.28), 0.5), at(0xF9FAFC, 0.5)),
        dark: .down(at(rgb(0x000000, 0.6), 0.5), at(rgb(0xF3EFE9, 0.1), 0.5)))
    static let settingsGroove = Paint(light: .down(at(rgb(0x2D2F32, 0.22), 0.5), at(0xF9FAFC, 0.5)),
        dark: .down(at(rgb(0x000000, 0.55), 0.5), at(rgb(0xF3EFE9, 0.1), 0.5)))
    static let cast = Paint(light: .across(at(rgb(0x2D2F32, 0.34), 0), at(rgb(0x2D2F32, 0.12), 0.25), at(rgb(0x2D2F32, 0), 1)),
        dark: .across(at(rgb(0x000000, 0.6), 0), at(rgb(0x000000, 0.25), 0.3125), at(rgb(0x000000, 0), 1)))
    /// The arm on the transcript's disc, on the file's, and its base.
    static let arm = Paint(light: .across(at(0xEBEDF1, 0), at(0xD1D3D7, 1)),
        dark: .across(at(0x303137, 0), at(0x222329, 1)))
    static let deckArm = Paint(light: .across(at(0xD1D3D7, 0), at(0xEBEDF1, 1)),
        dark: .across(at(0x222329, 0), at(0x303137, 1)))
    static let armBase = Paint(light: .down(at(0xEBEDF1, 0), at(0xCED0D4, 1)),
        dark: .down(at(0x303137, 0), at(0x202127, 1)))
    /// The microphone's plug, the rings round its body, its knobs' caps, the screws of its base.
    static let micPlug = Paint(.across(at(0x0C0C0D, 0), at(0x444549, 0.34), at(0x252628, 0.6), at(0x0B0908, 1)))
    static let micRing = Paint(light: .down(at(rgb(0x000000, 0.32), 0), at(rgb(0x000000, 0.12), 0.66), at(rgb(0xFFFFFF, 0.85), 0.66)),
        dark: .down(at(rgb(0x000000, 0.32), 0), at(rgb(0x000000, 0.12), 0.66), at(rgb(0xF3EFE9, 0.2), 0.66)))
    static let micKnobCap = Paint(light: .down(at(0xF5F6FA, 0), at(0xC7C9CD, 1)), dark: .down(at(0x4E4F54, 0), at(0x2D2E34, 1)))
    static let micScrew = Paint(light: .down(at(0x7C7E81, 0), at(0xCDCFD3, 1)), dark: .down(at(0x06070A, 0), at(0x303137, 1)))
    /// The disc on the pairing picture's Mac: its label, groove and black, places in parts of the 48 pt disc's corner distance.
    static let ticketTop = Paint(.down(at(rgb(0x000000, 0.34), 0), at(rgb(0x000000, 0), 1)))
    static let pairDisc = Paint(.round(at(0xE7E9ED, 0), at(0xE7E9ED, 7 / 33.9411), at(0x26272A, 7.5 / 33.9411), at(0x26272A, 11 / 33.9411), at(0x141416, 12 / 33.9411)))
    /// The microphone's grille behind its holes, the light and shade over them, its body, its knobs and the nut on its post.
    static let micMesh = Layers(light: [.ellipse(CGSize(width: 1.2, height: 0.9), relative: true, UnitPoint(x: 0.36, y: 0.18), [at(0x4C4E51, 0), at(0x303134, 0.42), at(0x22201B, 0.78)])],
        dark: [.ellipse(CGSize(width: 1.2, height: 0.9), relative: true, UnitPoint(x: 0.36, y: 0.18), [at(0x1C1D23, 0), at(0x0F1014, 0.42), at(0x060609, 0.78)])])
    // Clear in its own color, not black: the same to CSS and SwiftUI, and a snapshot's bitmap does not darken it on the way.
    static let micSheen = Layers([.ellipse(CGSize(width: 60, height: 110), relative: false, UnitPoint(x: 0.31, y: 0.3), [at(rgb(0xF3F5F9, 0.13), 0), at(rgb(0xF3F5F9, 0), 1)]),
        .paint(.across(at(rgb(0x000000, 0.5), 0), at(rgb(0x000000, 0), 0.2), at(rgb(0x000000, 0), 0.76), at(rgb(0x000000, 0.55), 1)))])
    static let micBarrel = Layers(light: [.paint(.down(at(rgb(0x000000, 0.34), 0), at(rgb(0x000000, 0), 0.06))), .paint(.down(at(rgb(0x000000, 0), 0.7), at(rgb(0x000000, 0.2), 1))), .paint(mc.light)],
        dark: [.paint(.down(at(rgb(0x000000, 0.34), 0), at(rgb(0x000000, 0), 0.06))), .paint(.down(at(rgb(0x000000, 0), 0.7), at(rgb(0x000000, 0.2), 1))), .paint(mc.dark)])
    static let micKnob = Layers(light: [.spokes(10, [at(rgb(0x000000, 0.28), 0), at(rgb(0x000000, 0.28), 0.4), at(rgb(0x000000, 0), 0.4), at(rgb(0x000000, 0), 1)]), .paint(.down(at(0xD9DBDF, 0), at(0x8D8F93, 1)))],
        dark: [.spokes(10, [at(rgb(0x000000, 0.4), 0), at(rgb(0x000000, 0.4), 0.4), at(rgb(0x000000, 0), 0.4), at(rgb(0x000000, 0), 1)]), .paint(.down(at(0x58585C, 0), at(0x26272C, 1)))])
    static let micNut = Layers(light: [.stripes(4, [at(rgb(0x000000, 0.22), 0), at(rgb(0x000000, 0.22), 0.25), at(rgb(0x000000, 0), 0.25), at(rgb(0x000000, 0), 1)]), .paint(mt.light)],
        dark: [.stripes(4, [at(rgb(0x000000, 0.22), 0), at(rgb(0x000000, 0.22), 0.25), at(rgb(0x000000, 0), 0.25), at(rgb(0x000000, 0), 1)]), .paint(mt.dark)])
    /// The pairing picture's Mac keyboard: its lit front edge, 3 of its 13 pt, over the metal of the microphone's post.
    static let pairKeyboard = Layers(light: [.paint(.down(at(rgb(0xFFFFFF, 0.85), 0), at(rgb(0x000000, 0), 3 / 13))), .paint(mt.light)],
        dark: [.paint(.down(at(rgb(0xF3EFE9, 0.2), 0), at(rgb(0x000000, 0), 3 / 13))), .paint(mt.dark)])

    // MARK: Shadows

    /// A cap's light and shade at rest and held; the shadow a key throws; the lit edge under what is cut in.
    static let bevel = Shades(light: [.inset(0, 2, 1, 0, rgb(0xFFFFFF)), .inset(0, -6, 6, -2, s.opacity(0.17)), .inset(4, 0, 5, -4, s.opacity(0.2)), .inset(-4, 0, 5, -4, s.opacity(0.2))],
        dark: [.inset(0, 2, 1, 0, rgb(0xF3EFE9, 0.22)), .inset(0, -6, 6, -2, rgb(0x000000, 0.34))])
    static let bevelDown = Shades(light: [.inset(0, 2, 4, 0, s.opacity(0.24))],
        dark: [.inset(0, 2, 4, 0, rgb(0x000000, 0.55))])
    static let ground = Shades(light: [.drop(0, 1, 1, 0, s.opacity(0.38)), .drop(0, 5, 5, 0, s.opacity(0.2))],
        dark: [.drop(0, 1, 1, 0, rgb(0x000000, 0.6)), .drop(0, 5, 5, 0, rgb(0x000000, 0.34))])
    static let groundSunk = Shades(.drop(0, 1, 0, 0, lip))
    static let inkBevel = Shades(light: [.inset(0, 2, 1, 0, rgb(0xF0F2F6, 0.3)), .inset(0, -7, 7, -2, rgb(0x000000, 0.45))],
        dark: [.inset(0, 2, 1, 0, rgb(0xFFFFF8)), .inset(0, -7, 7, -2, rgb(0x18191E, 0.28))])
    static let inkBevelDown = Shades(.inset(0, 2, 5, 0, rgb(0x000000, 0.4)))
    static let coBevel = Shades(light: [.inset(0, 2, 1, 0, rgb(0xFFDECE, 0.55)), .inset(0, -7, 7, -2, rgb(0x5A1405, 0.35))],
        dark: [.inset(0, 2, 1, 0, rgb(0xFFEBE1, 0.6)), .inset(0, -7, 7, -2, rgb(0x5A1405, 0.3))])
    static let coBevelDown = Shades(.inset(0, 2, 5, 0, rgb(0x3C0A00, 0.42)))
    /// The chosen row's glyph.
    static let lbk = Shades(light: [.inset(0, 1, 0, 0, rgb(0xF0F2F6, 0.28)), .box(0, 1, 1, 0, s.opacity(0.4))],
        dark: [.inset(0, 1, 0, 0, rgb(0xFFFFF8)), .box(0, 1, 1, 0, rgb(0x000000, 0.6))])
    /// What is cut in.
    static let fieldInset = Shades(.inset(0, 2, 3, 0, s.opacity(0.26)))
    static let editInset = Shades(.inset(0, 2, 3, 0, s.opacity(0.24)))
    static let openInset = Shades(.inset(0, 3, 5, 0, s.opacity(0.2)))
    static let glassInset = Shades(.inset(0, 5, 9, 0, rgb(0x000000, 0.5)))
    /// The display's plate set deep in its frame, as in the launch film: a soft shadow down from the top and in from the sides.
    static let plateInset = Shades(.inset(0, 16, 30, 0, rgb(0x000000, 0.5)), .inset(0, 0, 22, 2, rgb(0x04060B, 0.45)))
    /// Faces of what lies on top and of a body, and the shadows they throw. `groundPanel`: on glass.
    static let overBevel = Shades(light: [.inset(0, 2, 1, 0, rgb(0xF9FAFC, 0.9))],
        dark: [.inset(0, 2, 1, 0, rgb(0xF3EFE9, 0.09))])
    static let bodyBevel = Shades(.inset(0, 2, 1, 0, lip), .inset(0, -8, 9, -3, s.opacity(0.13)), .inset(5, 0, 6, -5, s.opacity(0.16)), .inset(-5, 0, 6, -5, s.opacity(0.16)))
    static let groundOver = Shades(light: [.drop(0, 2, 2, 0, s.opacity(0.26)), .drop(0, 14, 18, 0, s.opacity(0.24))],
        dark: [.drop(0, 2, 2, 0, rgb(0x000000, 0.5)), .drop(0, 14, 18, 0, rgb(0x000000, 0.45))])
    static let groundBody = Shades(.drop(0, 1, 1, 0, s.opacity(0.4)), .drop(0, 8, 9, 0, s.opacity(0.22)))
    static let groundPanel = Shades(.drop(0, 2, 2, 0, rgb(0x000000, 0.55)), .drop(0, 10, 14, 0, rgb(0x000000, 0.5)))
    /// The disc in its well, and the arm.
    static let wellShade = Shades(.inset(0, 4, 7, 0, rgb(0x000000, 0.5)), .inset(0, 0, 0, 1, pe), .box(0, 1, 0, 0, lip))
    static let discShade = Shades(.inset(0, 1.5, 0, 0, rgb(0xF0F2F6, 0.28)), .inset(0, -2, 1, 0, rgb(0x000000, 0.5)), .inset(0, 0, 0, 1, rgb(0xF0F2F6, 0.08)), .box(0, 2, 3, 0, rgb(0x000000, 0.45)))
    static let armShade = Shades(light: [.inset(0, 0, 0, 0.5, s.opacity(0.5)), .inset(0, 1, 0, 0, rgb(0xFFFFFF, 0.8)), .inset(0, -2, 2, 0, s.opacity(0.2))],
        dark: [.inset(0, 0, 0, 1, rgb(0xF3EFE9, 0.28)), .inset(0, -2, 2, 0, rgb(0x000000, 0.35))])
    static let armDrop = Shades(.drop(0, 2, 1.5, 0, rgb(0x000000, 0.45)))
    static let deckArmDrop = Shades(.drop(0, 4, 3, 0, rgb(0x000000, 0.42)))
    static let armBaseShade = Shades(light: [.inset(0, 0, 0, 0.5, s.opacity(0.5)), .inset(0, 1.5, 0, 0, rgb(0xFFFFFF, 0.8)), .inset(0, -2, 2, 0, s.opacity(0.2)), .box(0, 2, 3, 0, s.opacity(0.45))],
        dark: [.inset(0, 0, 0, 1, rgb(0xF3EFE9, 0.28)), .inset(0, -2, 2, 0, rgb(0x000000, 0.35)), .box(0, 2, 3, 0, rgb(0x000000, 0.6))])
    /// Edges of the paper, the key row and the sidebar.
    static let paperShade = Shades(.inset(7, 0, 6, -6, ps), .box(0.5, 0, 0, 0, pe))
    static let bedShade = Shades(.box(0, -0.5, 0, 0, pe), .box(0, -2, 4, 0, ps))
    static let sideShade = Shades(.box(0.5, 0, 0, 0, pe))
    static let footShade = Shades(.box(0, -0.5, 0, 0, pe))
    /// The empty library's tray; a tip.
    static let trayShade = Shades(light: [.inset(0, 1, 2, 0, s.opacity(0.28)), .box(0, 1, 0, 0, rgb(0xF9FAFC))],
        dark: [.inset(0, 1, 3, 0, rgb(0x000000, 0.6)), .box(0, 1, 0, 0, rgb(0xF3EFE9, 0.16))])
    static let tipShade = Shades(.box(0, 0, 0, 0.5, edge), .box(0, 4, 10, 0, s.opacity(0.26)))
    /// The microphone: the shadow of what rises, and the edges, light and shade of its parts.
    static let micDrop = Shades(.drop(0, 2, 1, 0, s.opacity(0.3)), .drop(0, 20, 18, 0, s.opacity(0.32)))
    static let micHeadShade = Shades(.inset(0, 0, 0, 0.75, mh), .inset(0, 3, 2, 0, ml), .inset(0, -5, 6, 0, s.opacity(0.28)))
    static let micMeshShade = Shades(.box(0, 0, 0, 1, rgb(0x000000, 0.55)), .box(0, 1, 0, 1.5, ml))
    static let micSheenShade = Shades(.inset(0, 9, 14, 0, rgb(0x000000, 0.5)), .inset(0, -4, 8, 0, rgb(0x000000, 0.35)))
    /// Over the board's sheen: the launch film's cool inner shadow round the grille's edge (SPEC "Allowed differences").
    static let micFilmShade = Shades(.inset(0, 0, 40, 12, rgb(0x04060B, 0.9)))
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
    static let ticketShade = Shades(.box(0, 2, 3, 0, s.opacity(0.35)), .box(0, 0, 0, 0.5, rgb(0x2D2F32, 0.4)))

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
    /// The Connect App sheet's blank app tile (`.ca-ic`): 18 pt, rounded 5.
    static let appTileRadius: CGFloat = 5

    private static func rgb(_ hex: UInt32, _ alpha: Double = 1) -> Color { Color(nsColor: NSColor(hex: hex).withAlphaComponent(alpha)) }
    private static func at(_ hex: UInt32, _ place: Double) -> Gradient.Stop { at(rgb(hex), place) }
    private static func at(_ color: Color, _ place: Double) -> Gradient.Stop { .init(color: color, location: place) }
}

/// Onboarding V5's own (`V5-*`, SPEC.md "Tokens"): the custom properties and pictures no other board has, apart from the
/// Instrument's tokens of the same kind (`Instrument.Onboarding.well` is not `wellFill`). Step 7's rig has its own palette, `Rig`.
extension Instrument {
    nonisolated enum Onboarding {
        /// What is cut into the plate (`--well`), the shade inside its edge (`--cutD`) and the plate's lit edge under it (`--cutL`).
        static let well = Color(light: 0xDCDEE3, dark: 0x0C0D11)
        static let cutDark = Color(light: 0x161820, 0.16, dark: 0x000000, 0.7)
        static let cutLight = Color(light: 0xFFFFFF, 0.9, dark: 0xFFFFFF, 0.05)
        /// The V5 boards' flat key wall (`--kwall`) and rim (`--rim`), where the Instrument's key has gradients.
        static let keyWall = Color(light: 0x8F9195, dark: 0x030304)
        static let keyRim = Color(light: 0x2D2F32, 0.42, dark: 0xF3EFE9, 0.3)
        /// The V5 boards' display (`.glass`): dark in both modes, top to bottom, its holes and their faint lip.
        static let glassTop = Color(light: 0x1E1F21, dark: 0x1E1F21)
        static let glassBottom = Color(light: 0x171819, dark: 0x171819)
        static let glassHole = Color(light: 0x0A0B0C, dark: 0x0A0B0C)
        static let glassHoleLip = Color(light: 0xFFFFFF, 0.055, dark: 0xFFFFFF, 0.055)
        /// A lit hole of a voice, your own or a summary's: the warm white (`#F4ECDF`). The call's voice is `gb`.
        static let voice = Color(light: 0xF4ECDF, dark: 0xF4ECDF)
        /// A speaker other than the first, on a meeting card and in a folder (step 4).
        static let speakerOther = Color(light: 0x6E6A63, dark: 0xA9A49D)
        /// A drop shadow (black at .35): a meeting card's in step 4, the System Settings pane's and macOS's pointer's in step 3.
        static let dropShadow = Color(light: 0x000000, 0.35, dark: 0x000000, 0.35)
        /// Step 4's picture: a flat folder front's shade inside its top and an open one's light along its top.
        static let faceDownShade = Color(light: 0x000000, 0.12, dark: 0x000000, 0.12)
        static let faceShine = Color(light: 0xFFFFFF, 0.5, dark: 0xFFFFFF, 0.5)
        /// The row in step 3's picture of System Settings: `color-mix(in srgb, var(--plate) 55%, var(--sheet))`.
        static let paneRow = Color(light: 0xF0F2F5, dark: 0x15161B)
        /// Step 3's picture of macOS: the switch's knob shadow, the pointer's fill and edge (its shadow is `dropShadow`).
        static let knobShadow = Color(light: 0x000000, 0.3, dark: 0x000000, 0.3)
        static let pointerFill = Color(light: 0x111111, dark: 0x111111)
        static let pointerEdge = Color(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// A well's cut (`inset 0 2px 3px --cutD, inset 0 0 0 1px --cutD`), a field's and a switch's shallower one, the
        /// display's (`.glass`), and the chosen row's light along its top.
        static let wellCut = Shades(.inset(0, 2, 3, 0, cutDark), .inset(0, 0, 0, 1, cutDark))
        static let fieldCut = Shades(.inset(0, 1, 2, 0, cutDark), .inset(0, 0, 0, 1, cutDark))
        static let glassCut = Shades(.inset(0, 2, 6, 0, Color(light: 0x000000, 0.55, dark: 0x000000, 0.55)),
                                     .inset(0, 0, 0, 1, Color(light: 0x000000, 0.5, dark: 0x000000, 0.5)))
        static let rowBevel = Shades(.inset(0, 2, 1, 0, faceShine))
    }
}

/// Step 7's picture (`V5-first*`, ReadyPicture.swift): the desk, the units and their glass, the lamps, cables and jacks, and the
/// icon's microphone base, from the boards' CSS and the icon's SVG. A picture's own paints, as the microphone's above; what it shares
/// with the other V5 boards (`keyRim`, `keyWall`, `cutDark`, `cutLight`, `glassHole`, `voice` of `Onboarding`) is not here again.
extension Instrument.Onboarding {
    nonisolated enum Rig {
        static let deskLight = Color(light: 0xFFFFFF, 0.75, dark: 0xA0AAC8, 0.10)
        static let deskEdge = Color(light: 0x181C2C, 0.13, dark: 0x000000, 0.55)
        static let desk0 = Color(light: 0xDCDEE3, dark: 0x0C0D10)
        static let desk1 = Color(light: 0xE6E8EC, dark: 0x14151A)
        static let desk2 = Color(light: 0xECEEF1, dark: 0x1A1B21)
        static let desk3 = Color(light: 0xE9EBEE, dark: 0x17181D)
        static let desk4 = Color(light: 0xDDDFE4, dark: 0x0D0E12)
        static let floorShade = Color(light: 0x14161E, 0.34, dark: 0x000000, 0.8)
        static let brush = Color(light: 0x000000, 0.014, dark: 0xFFFFFF, 0.012)
        static let unitTop = Color(light: 0xFFFFFF, 0.85, dark: 0xFFFFFF, 0.09)
        static let unitFoot = Color(light: 0x000000, 0.06, dark: 0x000000, 0.3)
        static let wallShade = Color(light: 0x000000, 0.25, dark: 0x000000, 0.6)
        static let unitDrop = Color(light: 0x14161E, 0.45, dark: 0x000000, 0.8)
        static let bezel = Color(light: 0x000000, 0.07, dark: 0x000000, 0.07)
        static let faceShade = Color(light: 0x000000, 0.28, dark: 0x000000, 0.28)
        static let dial0 = Color(light: 0xFBF5E8, dark: 0xFBF5E8)
        static let dial1 = Color(light: 0xEAE0CC, dark: 0xEAE0CC)
        static let print = Color(light: 0x2A2620, dark: 0x2A2620)
        static let printRed = Color(light: 0xB7432E, dark: 0xB7432E)
        static let dome = Color(light: 0x2B2C30, dark: 0x2B2C30)
        static let domeRim = Color(light: 0xFFFFFF, 0.22, dark: 0xFFFFFF, 0.22)
        static let needle = Color(light: 0x1E1C18, dark: 0x1E1C18)
        static let needleShade = Color(light: 0x000000, 0.18, dark: 0x000000, 0.18)
        static let sheen0 = Color(light: 0xFFFFFF, 0.11, dark: 0xFFFFFF, 0.11)
        static let sheen1 = Color(light: 0xFFFFFF, 0.035, dark: 0xFFFFFF, 0.035)
        static let sheenTop = Color(light: 0xFFFFFF, 0.07, dark: 0xFFFFFF, 0.07)
        static let sheenEdge = Color(light: 0xFFFFFF, 0.08, dark: 0xFFFFFF, 0.08)
        static let glass0 = Color(light: 0x222326, dark: 0x222326)
        static let glass1 = Color(light: 0x151617, dark: 0x151617)
        static let glassShade = Color(light: 0x000000, 0.6, dark: 0x000000, 0.7)
        static let glassEdge = Color(light: 0x000000, 0.6, dark: 0x000000, 0.8)
        static let glassBezel = Color(light: 0x000000, 0.08, dark: 0x000000, 0.35)
        static let holeRim = Color(light: 0xFFFFFF, 0.05, dark: 0xFFFFFF, 0.05)
        static let glassInk = Color(light: 0xECE8E2, dark: 0xECE8E2)
        /// The status under the time while it waits for the Ready lamp.
        static let glassInkWaiting = Color(light: 0xECE8E2, 0.62, dark: 0xECE8E2, 0.62)
        static let timeGlow = Color(light: 0xECE8E2, 0.18, dark: 0xECE8E2, 0.18)
        static let dotGlow = Color(light: 0xF4ECDF, 0.8, dark: 0xF4ECDF, 0.8)
        static let vent = Color(light: 0x0A0B0E, 0.5, dark: 0x050507, 1)
        static let ventShade = Color(light: 0x000000, 0.5, dark: 0x000000, 0.5)
        static let foot0 = Color(light: 0x2A2B2F, dark: 0x2A2B2F)
        static let foot1 = Color(light: 0x151619, dark: 0x151619)
        static let screwShade = Color(light: 0x000000, 0.22, dark: 0x000000, 0.22)
        static let screwSlot = Color(light: 0x282A2E, 0.7, dark: 0x282A2E, 0.7)
        static let metal0 = Color(light: 0xFAFAFB, dark: 0xFAFAFB)
        static let metal1 = Color(light: 0xC4C6CB, dark: 0xC4C6CB)
        static let metal2 = Color(light: 0x8C8E94, dark: 0x8C8E94)
        static let knob = Color(light: 0x2A2B2F, dark: 0x2A2B2F)
        static let knobShade = Color(light: 0x000000, 0.22, dark: 0x000000, 0.22)
        static let knobTooth = Color(light: 0xFFFFFF, 0.22, dark: 0xFFFFFF, 0.22)
        static let knobMark = Color(light: 0x22201B, dark: 0x22201B)
        static let cap0 = Color(light: 0xF6F7F9, dark: 0xF6F7F9)
        static let cap1 = Color(light: 0xD3D5DA, dark: 0xD3D5DA)
        static let cap2 = Color(light: 0xA9ABB1, dark: 0xA9ABB1)
        static let capEdge = Color(light: 0x000000, 0.25, dark: 0x000000, 0.25)
        static let capRing = Color(light: 0xFFFFFF, 0.5, dark: 0xFFFFFF, 0.5)
        static let lampRing = Color(light: 0xC6C8CD, dark: 0x45464C)
        static let lampRingEdge = Color(light: 0x000000, 0.28, dark: 0x000000, 0.6)
        static let lampGlow = Color(light: 0x218041, 0.7, dark: 0x69C27E, 0.6)
        static let ledShine = Color(light: 0xA6CCB3, dark: 0xC3E7CB)
        static let lampOff = Color(light: 0x7E8084, dark: 0x96989C)
        static let offShine = Color(light: 0xFFFFFF, 0.35, dark: 0xFFFFFF, 0.35)
        static let lampOffShade = Color(light: 0x000000, 0.35, dark: 0x000000, 0.5)
        static let glassRing = Color(light: 0x3A3B40, dark: 0x3A3B40)
        static let glassLampGlow = Color(light: 0x218041, 0.7, dark: 0x69C27E, 0.7)
        static let glassLampOff = Color(light: 0x96989C, dark: 0x96989C)
        static let glassOffShine = Color(light: 0xFFFFFF, 0.25, dark: 0xFFFFFF, 0.25)
        static let glow = Color(light: 0xF4ECDF, 0.6, dark: 0xF4ECDF, 0.6)
        static let cable = Color(light: 0x1E1F23, dark: 0x34353B)
        static let cableLight = Color(light: 0xFFFFFF, 0.26, dark: 0xFFFFFF, 0.14)
        static let cableShade = Color(light: 0x14161E, 0.16, dark: 0x000000, 0.55)
        static let signal = Color(light: 0xFFFFFF, 0.75, dark: 0xFFFFFF, 0.75)
        static let jackShade = Color(light: 0x000000, 0.18, dark: 0x000000, 0.18)
        static let nut0 = Color(light: 0xE9EAED, dark: 0xE9EAED)
        static let nut1 = Color(light: 0xB7B9BE, dark: 0xB7B9BE)
        static let nut2 = Color(light: 0x83858B, dark: 0x83858B)
        static let nutDark0 = Color(light: 0x9A9CA2, dark: 0x9A9CA2)
        static let nutDark1 = Color(light: 0x65676D, dark: 0x65676D)
        static let nutDark2 = Color(light: 0x3C3E43, dark: 0x3C3E43)
        static let nutEdge = Color(light: 0x000000, 0.35, dark: 0x000000, 0.35)
        static let socket = Color(light: 0x0D0E10, dark: 0x0D0E10)
        static let boot0 = Color(light: 0x151619, dark: 0x151619)
        static let boot1 = Color(light: 0x3A3B40, dark: 0x3A3B40)
        static let boot2 = Color(light: 0x18191C, dark: 0x18191C)
        static let rib = Color(light: 0xFFFFFF, 0.14, dark: 0xFFFFFF, 0.14)
        static let rubber0 = Color(light: 0x4A4B50, dark: 0x4A4B50)
        static let rubber1 = Color(light: 0x26272B, dark: 0x26272B)
        static let rubber2 = Color(light: 0x151619, dark: 0x151619)
        static let knurl = Color(light: 0xFFFFFF, 0.18, dark: 0xFFFFFF, 0.18)
        static let pin = Color(light: 0x0B0B0D, dark: 0x0B0B0D)
        static let pinEdge = Color(light: 0xFFFFFF, 0.12, dark: 0xFFFFFF, 0.12)
        /// The loose plug (`V5-first-egg-*`): its shadow in the jack as it lifts, the empty jack's hole and rim, the end of its boot's
        /// shade, its metal's edge, and its shadow on the desk while it is held.
        static let liftShade = Color(light: 0x000000, 0.35, dark: 0x000000, 0.35)
        static let emptyHole = Color(light: 0x050506, dark: 0x050506)
        static let emptyRim = Color(light: 0xFFFFFF, 0.08, dark: 0xFFFFFF, 0.08)
        static let bootFoot = Color(light: 0x121315, dark: 0x121315)
        static let plugEdge = Color(light: 0x000000, 0.3, dark: 0x000000, 0.3)
        static let heldShade = Color(light: 0x14161E, 0.16, dark: 0x14161E, 0.16)
        /// The summary printer: its slot's shade, the page's paper (top, bottom), edge and shade at its foot, its printed title, bullets
        /// and lines, and the paper roll in its glass with the core at each end.
        static let slotShade = Color(light: 0x000000, 0.7, dark: 0x000000, 0.7)
        static let page0 = Color(light: 0xFFFFFF, dark: 0xE9E6E0)
        static let page1 = Color(light: 0xF7F5F0, dark: 0xD9D6D0)
        static let pageEdge = Color(light: 0x000000, 0.14, dark: 0x000000, 0.14)
        static let pageFoot = Color(light: 0x000000, 0.12, dark: 0x000000, 0.12)
        static let pageTitle = Color(light: 0x2A2620, 0.8, dark: 0x2A2620, 0.8)
        static let pageBullet = Color(light: 0x2A2620, 0.55, dark: 0x2A2620, 0.55)
        static let pageLine = Color(light: 0x2A2620, 0.38, dark: 0x2A2620, 0.38)
        static let roll0 = Color(light: 0xB9AF9E, dark: 0xB9AF9E)
        static let roll1 = Color(light: 0xF6F1E7, dark: 0xF6F1E7)
        static let roll2 = Color(light: 0xFBF7EF, dark: 0xFBF7EF)
        static let roll3 = Color(light: 0xE4DCCD, dark: 0xE4DCCD)
        static let roll4 = Color(light: 0xA99E8B, dark: 0xA99E8B)
        static let rollCore0 = Color(light: 0x6A6B70, dark: 0x6A6B70)
        static let rollCore1 = Color(light: 0x1A1B1E, dark: 0x1A1B1E)
        static let micBody0 = Color(light: 0xF3ECE0, dark: 0xF3ECE0)
        static let micBody1 = Color(light: 0xE9E1D3, dark: 0xE9E1D3)
        static let micBodyDark0 = Color(light: 0x352F28, dark: 0x352F28)
        static let micBodyDark1 = Color(light: 0x2E2822, dark: 0x2E2822)
        static let micBaseEdge = Color(light: 0x3E2A10, 0.35, dark: 0x3E2A10, 0.35)
        static let micBaseLight = Color(light: 0xFFFFFF, 0.85, dark: 0xFFEED2, 0.2)
        static let micScrew0 = Color(light: 0x8C7B63, dark: 0x8C7B63)
        static let micScrew1 = Color(light: 0xD8CDBC, dark: 0xD8CDBC)
        static let micScrewDark0 = Color(light: 0x14110D, dark: 0x14110D)
        static let micScrewDark1 = Color(light: 0x5C5247, dark: 0x5C5247)
        static let post0 = Color(light: 0x75664F, dark: 0x75664F)
        static let post1 = Color(light: 0xCFC3B0, dark: 0xCFC3B0)
        static let post2 = Color(light: 0xEFE7DA, dark: 0xEFE7DA)
        static let post3 = Color(light: 0xB3A58F, dark: 0xB3A58F)
        static let postDark0 = Color(light: 0x2A251F, dark: 0x2A251F)
        static let postDark1 = Color(light: 0x5F5549, dark: 0x5F5549)
        static let postDark2 = Color(light: 0x8A7E70, dark: 0x8A7E70)
        static let postDark3 = Color(light: 0x4A4239, dark: 0x4A4239)
    }
}

extension Color {
    /// A color with its alpha in each mode. Off the main actor: accessibility clients resolve colors outside any actor.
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

    /// This move, waiting `ms` first: where a part comes in after another.
    func after(_ ms: Double) -> Move { with { $0.delay = ms } }
    /// A wait alone, between the parts of a schedule: its `delay`, nothing moves.
    static func wait(_ ms: Double) -> Move { Move(ms: 0, delay: ms) }
    /// Its travel alone, which Reduce Motion skips, where its fade (`stays`) still plays.
    var travelOnly: Move { with { $0.stays = false } }

    private func with(_ change: (inout Move) -> Void) -> Move {
        var move = self
        change(&move)
        return move
    }

    func animation(reduceMotion: Bool) -> Animation? {
        guard stays || !reduceMotion else { return nil }
        let (x1, y1, x2, y2) = curve.controls
        let once = Animation.timingCurve(x1, y1, x2, y2, duration: ms / 1000).delay(delay / 1000)
        return loops ? once.repeatForever(autoreverses: false) : once
    }

    static let keyDown = Move(ms: 70)
    static let keyUp = Move(ms: 150)
    /// A lamp going dark (`LampLight.offMs`); it lights by `LampLight`.
    static let lamp = Move(ms: LampLight.offMs)
    /// The microphone, up on its post.
    static let rise = Move(ms: 350, curve: .travel)
    static let arm = Move(ms: 350, curve: .travel)
    /// The start page's grille, once a launch: the launch film's ending in 1200 ms; its light climbs from the bottom row, holds, and a
    /// ring closes on one hole (`Grille.wake`, which has the curves).
    static let wake = Move(ms: 1200, curve: .linear)
    /// The microphone or the file's disc, in place of the other.
    static let drawingIn = Move(ms: 200, stays: true)
    static let discGrow = Move(ms: 450, curve: .smoothstep)
    /// The file's settings, up and in; with Transcribe their printed choices, in.
    static let panelIn = Move(ms: 240, delay: 90)
    static let printIn = Move(ms: 240)
    /// The disc and the playheads follow the time.
    static let follow = Move(ms: 250, curve: .linear)
    /// A download that keeps going: a haze runs along the lit ticks, from the start to the lit edge, over and over.
    static let haze = Move(ms: 1800, curve: .linear, loops: true)
    static let paperIn = Move(ms: 260)
    /// Copy's check in place of its icon, and back.
    static let copied = Move(ms: 180, stays: true)
    static let textIn = Move(ms: 260, stays: true)
    /// A note, error or fix key that goes: a fade, quicker than it came (`AnyTransition.note`).
    static let noteOut = Move(ms: 150, stays: true)
    static let machineIn = Move(ms: 260, delay: 60)
    /// The paper's width and the disc's place, when Speakers is pressed.
    static let speakers = Move(ms: 220)
    /// Summarizing in the library. `dashes`: the pairing picture's lines, on no screen since S46 (as `pair*`).
    static let spin = Move(ms: 1400, curve: .linear, loops: true)
    static let dashes = Move(ms: 1200, curve: .linear, loops: true)
    // Onboarding (V5): drafts for the motion polish sprint, the boards' values. Each plays once, on its step or its event; with Reduce
    // Motion each is at once, the still. Not in `tokens.json`: S-1-start, which tokens.py reads, has none of them.
    /// The onboarding window comes in, opacity 0 to 1; once a launch, on the welcome.
    static let windowIn = Move(ms: 260)
    /// A step gives way to the next: the old page fades out, then the new one in. Opacity only, as no Back key leads anywhere and
    /// the wells must not travel; both stay with Reduce Motion.
    static let pageOut = Move(ms: 90, curve: .linear, stays: true)
    static let pageIn = Move(ms: 240, delay: 60, stays: true)
    /// A step dot takes its new colour.
    static let dotTurn = Move(ms: 180)
    /// A project's folder opens: its front turns 0 to -52 degrees about its bottom edge.
    static let folderOpen = Move(ms: 300, curve: .travel)
    /// A meeting card along its path into the folder.
    static let cardDrop = Move(ms: 900, curve: .travel)
    static let folderShut = Move(ms: 250)
    /// A number gives way to the next.
    static let count = Move(ms: 180)
    /// The light along a cable (step 7).
    static let signal = Move(ms: 450, curve: .linear)
    /// A grille hole wakes, from .4 and dark to its brightness (steps 2, 3, 5 and 6). The longest; a hole may take 280 to 500 ms and waits
    /// by its place: set `ms` and `delay` on a copy.
    static let holeWake = Move(ms: 500)
    /// Step 2b's lines of text, when Download starts them again: the holes fade out (opacity only, so it stays with Reduce Motion).
    static let linesOut = Move(ms: 180, stays: true)
    /// The macOS pointer to the switch (step 3).
    static let pointer = Move(ms: 600, curve: .travel)
    /// The onboarding window fades out over the main window (Get Started); with Reduce Motion too.
    static let settle = Move(ms: 260, stays: true)
    // Onboarding (V5), drafts as the ones above, the steps' own (SPEC.md "Motion", rows marked draft).
    /// The welcome opens: the microphone up on the out curve, so it is seen to rise as it fades in (`drawingIn`), then the headline
    /// up and in (`textIn`).
    static let welcomeRise = Move(ms: 350).after(120)
    static let welcomeIn = drawingIn.after(120)
    static let welcomeHeadline = textIn.after(300)
    /// Step 3's explanation, once as it opens: macOS's pointer fades in, the switch slides on, the grille wakes faster than an
    /// answer's (`holeWake`). The call's card answers so many ms after the microphone's.
    static let pointerIn = Move(ms: 200, curve: .linear)
    static let switchSlide = Move(ms: 200)
    static let explainWake = Move(ms: 280)
    static let answerLag = wait(120)
    /// The explanation's schedule, card A from 0 and card B the same `explainSecondCard` later: the pointer travels to the switch,
    /// clicks (down and up), the switch turns on, the grille lights.
    static let explainPointer = pointer.after(400)
    static let explainPress = keyDown.after(1000)
    static let explainRelease = keyUp.after(1070)
    static let explainSwitch = switchSlide.after(1110)
    static let explainLight = explainWake.after(1310)
    static let explainSecondCard = wait(1700)
    /// Step 4: a meeting comes back to the top of the picture, from 14 above, after the drops.
    static let cardBack = Move(ms: 260)
    /// Step 4's schedule: the first folder opens (`folderOpen`) 400 in and the next every 1150; its meeting leaves 120 after it
    /// opens (`cardDrop`), and it shuts as long after it opened as the drop takes. The meetings come back 1950 after the last drop
    /// starts, one every 70.
    static let firstDrop = folderOpen.after(400)
    static let dropEvery = wait(1150)
    static let cardLeaves = cardDrop.after(120)
    static let folderShutAfter = folderShut.after(cardDrop.ms)
    static let cardsBack = cardBack.after(1950)
    static let cardBackEvery = wait(70)
    /// A folder's count gives way to the next 1000 after its drop starts, as the front shuts on the meeting.
    static let countHit = count.after(1000)
    /// Step 5: the summary page's soft light wakes after the conversation's holes.
    static let pageGlow = holeWake.after(1300)
    /// After the last move of a picture's play: the timeline stops so long after, with the still drawn.
    static let settleSlack = wait(50)
    /// Step 7's power-up, each from the step's opening: the grille's glow strikes (`LampLight`'s strike, then settles), the light runs
    /// along each cable (`signal`), the glass's dots wake from the centre (the outermost last), its time comes in, the Ready lamp
    /// lights, and Get Started comes up and in with it (`machineIn`). One thing leads at a time: the summary's and the Mac's light
    /// leave as the call's lands and the needle kicks.
    static let glowStrike = Move(ms: LampLight.peakMs, delay: 300)
    static let glowSettle = Move(ms: 182, delay: 300 + LampLight.peakMs)
    static let micSignal = signal.after(450)
    static let linkSignal = signal.after(1150)
    static let summarySignal = signal.after(1600)
    static let macSignal = signal.after(1600)
    static let glassDots = Move(ms: 300, delay: 1150)
    static let glassDotsLast = Move(ms: 300, delay: 1150 + 260)
    static let rigClockIn = textIn.after(1200)
    static let readyLamp = Move(ms: LampLight.onMs, delay: 2560)
    static let readyWords = textIn.after(readyLamp.delay)
    static let getStartedIn = machineIn.after(readyLamp.delay)
    /// The printer's page, up out of its slot at a steady speed, as paper feeds, so long after its SUMMARY lamp strikes: in the
    /// power-up, or as the model comes later.
    static let pageFeed = Move(ms: 420, delay: 50, curve: .linear)
    /// The meter's needle, as the call's signal reaches it: kicks, falls back a little, then travels home.
    static let needleKick = Move(ms: 220)
    static let needleFall = Move(ms: 180)
    static let needleHome = Move(ms: 600, curve: .travel)
    /// Step 7's loose plug (`V5-first-egg-*`): a little out of its jack under the pointer, and back; caught, it stands up; let go, it
    /// falls to the desk, or lands in its jack and settles. `LoosePlug` plays the last four, each from where the plug is.
    static let plugLift = keyUp
    static let plugTurn = keyUp
    static let plugFall = Move(ms: 300, curve: .travel)
    static let plugLand = keyDown
    static let plugSettle = keyUp
    /// One drawing of the waves, the grille and the strip, in ms.
    static let frame = 42.0
}

extension AnyTransition {
    /// One mark giving way to another, as Copy's check does: in from half its size; with Reduce Motion, a fade.
    static func givesWay(_ reduceMotion: Bool) -> AnyTransition { reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity) }
    /// A note, error or fix key that appears reads as news, not as a layout jump: in by `textIn`, faded and 4 pt up; out by
    /// `noteOut`. With Reduce Motion only the fades.
    static func note(_ reduceMotion: Bool) -> AnyTransition {
        .asymmetric(insertion: (reduceMotion ? AnyTransition.opacity : .opacity.combined(with: .offset(y: 4))).animation(Move.textIn.animation(reduceMotion: reduceMotion)),
                    removal: AnyTransition.opacity.animation(Move.noteOut.animation(reduceMotion: reduceMotion)))
    }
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
    /// The onboarding bar's other keys: the large key's 15 pt at 500, on an 18 pt line.
    static let barKey = ui(15, 18, 500)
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
    /// "Recording" under the display's time, as the launch film's.
    static let recording = ui(19, 24)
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
    // Onboarding V5's headlines
    /// The welcome's (`V5-welcome`).
    static let welcome = ui(38, 41, 700, -0.028 * 38)
    /// Every other step's.
    static let stepTitle = ui(24, 30, 700, -0.018 * 24)
}

/// Onboarding V5's other texts, set by their boards' own rules (not in `tokens.json`, as the headlines), apart from the
/// Instrument's own styles: `TypeStyle.Onboarding.stepLine`.
extension TypeStyle {
    enum Onboarding {
        /// The line under a step's headline.
        static let stepLine = ui(15, 22)
        /// The info key's letter, on the key's whole 24 pt (`V5-info-options` C).
        static let infoLetter = ui(12, 24, 600)
        /// A meeting card's title and day (step 4's picture).
        static let meetingTitle = ui(12, 15, 600)
        static let meetingDay = ui(11, 14)
        /// Step 3's card: its title and macOS's answer beside it.
        static let sourceTitle = ui(17, 22, 700, -0.17)
        static let sourceStatus = ui(13, 18, 500)
        /// Step 3's picture of System Settings: its pane's title and the app's name in the row.
        static let paneTitle = ui(13, 16, 600)
        static let paneText = ui(13, 16)
        /// Step 7's picture: the units' engraved words (`.fp-engr`), large, small and the display's name, and the clock in its glass.
        static let engraved = ui(9, 10, 600, 0.12 * 9)
        static let engravedSmall = ui(8, 10, 500, 0.08 * 8)
        static let engravedName = ui(10, 10, 600, 0.16 * 10)
        static let rigClock = ui(64, 64, 500, -0.02 * 64, digits: true)

        private static func ui(_ size: CGFloat, _ line: CGFloat, _ weight: Int = 400, _ tracking: CGFloat = 0, digits: Bool = false) -> TypeStyle {
            TypeStyle(size: size, line: line, weight: weight, tracking: tracking, tabular: digits)
        }
    }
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
        // The time's line is lower than its letters: a Retina display cut them at the box. The box holds them (the baseline stays), the frame keeps the line.
        let box = style.line > style.size ? style.line : (1.25 * style.size).rounded(.up)
        return lineHeight(.exact(points: box))
            // The frame is as high as its lines; only the text in it moves.
            .padding(.top, style.drop)
            .padding(.bottom, style.line - box - style.drop)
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
