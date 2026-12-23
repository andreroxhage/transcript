/// Step 7's words (`V5-first*`): the picture's one label.
public enum ReadyWords {
    /// "a", "a and b", "a, b and c".
    public static func list(_ parts: [String]) -> String {
        parts.count < 2 ? parts.joined() : parts.dropLast().joined(separator: ", ") + " and " + parts.last!
    }

    /// A sentence's first letter in capitals, whatever its first word.
    public static func capitalized(_ sentence: String) -> String { sentence.prefix(1).uppercased() + sentence.dropFirst() }

    /// The rig's parts but the printer, round the rig: the boards name what is ready from the part after the one that is off.
    private static let round = ["microphone", "level meter", "display"]

    /// The picture's label, in the boards' words: what is ready, and what is not.
    public static func label(_ ready: ReadyState) -> String {
        let lamps = ready.lamps
        let on = [lamps.microphone, lamps.level, lamps.ready]
        var lit = ["the microphone", "the display", "the level meter"]
        if let off = on.firstIndex(of: false) {
            lit = (1...3).map { (off + $0) % 3 }.filter { on[$0] }.map { "the " + round[$0] }
            // The boards leave the printer's lit lamp out here; alone, it is what is ready.
            if lit.isEmpty, lamps.summary { lit = ["the summary printer"] }
        } else if lamps.summary {
            return "The microphone, the display, the level meter and the summary printer, cabled together, every lamp green: ready"
        }
        var dark = [String]()
        let out = [lamps.microphone ? nil : "microphone", lamps.level ? nil : "level meter", lamps.summary ? nil : "summary printer"].compactMap { $0 }
        if !out.isEmpty { dark.append("the " + list(out) + (out.count == 1 ? " lamp is off" : " lamps are off")) }
        if !lamps.ready { dark.append(ready.model == .downloading ? "the display waits for the speech model" : "the display has no speech model") }
        let first = lit.isEmpty ? "nothing is ready yet" : list(lit) + (lit.count == 1 ? " is ready" : " are ready")
        return capitalized(first) + "; " + list(dark)
    }

    /// The same while the microphone's plug is out (the egg's boards); nil when it is home, where nothing has changed.
    public static func label(plug: LoosePlug.Place) -> String? {
        switch plug {
        case .home: nil
        case .held: "The microphone plug is out of its jack; the microphone lamp is off"
        case .desk: "The microphone is unplugged; the microphone lamp is off"
        }
    }
}
