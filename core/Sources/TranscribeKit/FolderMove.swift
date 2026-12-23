import Foundation

/// The app's folder in Application Support, and the move to the new name's folder and settings (S50-D1, D3): what to do at launch is
/// decided here; the app does the file work.
public enum FolderMove {
    public enum Step: Equatable, Sendable { case useNew, move, useOld }

    /// A test copy (`….run`, mac/build.sh) or a binary run outside an app, which has no bundle id. Told by the id, never by where the
    /// app is: release.sh builds the owner's app in a work folder.
    public static func isTestCopy(bundleID: String?) -> Bool { bundleID.map { $0.isEmpty || $0.hasSuffix(".run") } ?? true }

    /// The folder's name: the app's own, or a test copy's, which never writes in the owner's and has nothing to move.
    public static func name(_ app: String, bundleID: String?) -> String { isTestCopy(bundleID: bundleID) ? app + "-run" : app }

    /// The owner's app only. `mayMove` is false for its headless runs (`--…`) and snapshot mode, which scripts and agents start: they
    /// use the old folder until the app itself has moved it. A new folder with anything in it is never replaced.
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

/// Where the speech models are: the app's own folder first and then, in a test copy, the installed app's, which it only reads.
public struct ModelFolders: Equatable, Sendable {
    /// Every download goes here (`model(_:in:)`).
    public let own: URL
    public let shared: URL?

    public init(own: URL, shared: URL?) { (self.own, self.shared) = (own, shared) }

    /// An app folder's Whisper models, one `<name>.bin` each.
    public static func models(in folder: URL) -> URL { folder.appending(path: "Models") }
    public static func model(_ name: String, in folder: URL) -> URL { models(in: folder).appending(path: name + ".bin") }

    /// Where the Whisper model is, or where a download puts it when it is in neither folder.
    public func model(_ name: String) -> URL { find { Self.model(name, in: $0) } }
    public var voice: URL { find { $0.appending(path: VoiceModel.silero.file) } }

    /// The Whisper models in both folders, by name without the extension.
    public var installed: [String] {
        let files = [own, shared].compactMap(\.self).flatMap { (try? FileManager.default.contentsOfDirectory(atPath: Self.models(in: $0).path)) ?? [] }
        return Set(files.filter { $0.hasSuffix(".bin") }.map { String($0.dropLast(4)) }).sorted()
    }

    /// A test copy's `shared`: where the installed app has its models today, under the old name until the move. Asks for the models
    /// only: a test copy never looks at what else is there.
    public static func sharedFolder(new: URL, old: URL) -> URL {
        let has = { (folder: URL) in
            [models(in: folder), folder.appending(path: VoiceModel.silero.file)].contains { FileManager.default.fileExists(atPath: $0.path) }
        }
        return has(new) || !has(old) ? new : old
    }

    private func find(_ file: (URL) -> URL) -> URL {
        let places = [own, shared].compactMap { $0.map(file) }
        return places.first { FileManager.default.fileExists(atPath: $0.path) } ?? places[0]
    }
}
