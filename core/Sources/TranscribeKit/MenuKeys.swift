import Foundation

/// Which line of a menu a key lights (docs/design/instrument/SPEC.md "Own menus, sheets and alerts"). A line is its name, or nil where it
/// cannot be chosen: a separator, or one that is off.
public enum MenuKeys {
    public enum Step: Sendable { case up, down, first, last }

    public static func move(_ step: Step, from lit: Int?, in lines: [String?]) -> Int? {
        let open = lines.indices.filter { lines[$0] != nil }
        return switch step {
        case .up: open.last { $0 < lit ?? lines.count } ?? open.last
        case .down: open.first { $0 > lit ?? -1 } ?? open.first
        case .first: open.first
        case .last: open.last
        }
    }

    /// What is typed is the start of a name. One letter goes on to the next line with it; more letters stay where they fit.
    public static func find(_ typed: String, from lit: Int?, in lines: [String?]) -> Int? {
        guard !typed.isEmpty else { return nil }
        let start = lit.map { typed.count == 1 ? $0 + 1 : $0 } ?? 0
        return (0..<lines.count).map { ($0 + start) % lines.count }.first {
            lines[$0]?.range(of: typed, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// What is open over the window, or Settings: the window in front.
    public enum Over: Sendable { case menu, dialog, settings }

    /// Whether a shortcut, spelled as the menu bar shows it ("⇧⌘Z"), goes on to the menu bar. Under a menu none of the app's does;
    /// under a dialog or an alert only Edit's; in Settings, which counts as a dialog, Edit's and Close. The system's Quit, Hide and
    /// Minimize always do.
    public static func passes(_ shortcut: String, under over: Over?) -> Bool {
        let system = ["⌘Q", "⌘H", "⌥⌘H", "⌘M"], edit = ["⌘Z", "⇧⌘Z", "⌘X", "⌘C", "⌘V", "⌘A"]
        return switch over {
        case nil: true
        case .menu: system.contains(shortcut)
        case .dialog: (system + edit).contains(shortcut)
        case .settings: (system + edit + ["⌘W"]).contains(shortcut)
        }
    }
}
