/// The move to the new name's folder and settings (S50-D1, D3): what to do at launch is decided here; the app does the file work.
public enum FolderMove {
    public enum Step: Equatable, Sendable { case useNew, move, useOld }

    /// `mayMove` is false for the test copy, which shares the owner's folder: it never copies the owner's library, and it uses
    /// the old folder until the owner's app has moved it. A new folder with anything in it is never replaced.
    public static func step(oldExists: Bool, newHasContent: Bool, mayMove: Bool) -> Step {
        if newHasContent || !oldExists { return .useNew }
        return mayMove ? .move : .useOld
    }

    /// Every file's size by its path in the folder, before and after the copy. Nil when the copy has every file whole.
    public static func mismatch(original: [String: Int64], copy: [String: Int64]) -> String? {
        for path in original.keys.sorted() {
            guard let size = copy[path] else { return "\(path) was not copied" }
            if size != original[path] { return "\(path) was not copied whole" }
        }
        return nil
    }

    /// The old settings go into the new store once, while it is still empty (only the owner's app asks: see `step`).
    public static func copiesSettings(old: [String: Any]?, new: [String: Any]?) -> Bool {
        old?.isEmpty == false && new?.isEmpty != false
    }
}
