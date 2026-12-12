import Foundation
import TranscribeKit

/// The move from the old name's folder and settings to the new name's (S50-D1): copy, check, then switch. The old folder and
/// the old settings are never changed or deleted. Runs once at launch, before anything reads the library or the settings.
enum DataMove {
    nonisolated static let oldName = "Transcribe", oldBundleID = "com.andreroxhage.transcribe"

    /// The folder this launch uses, and why the move failed, for one alert (D2).
    nonisolated static let atLaunch: (folder: URL, failure: Failure?) = {
        let base = URL.applicationSupportDirectory, id = Bundle.main.bundleIdentifier ?? ""
        // Only the owner's app, opened as an app, moves. Not the test copy (`….run`, mac/build.sh), which shares the owner's folder;
        // not a binary run outside its app; not a headless run (`--…`) or snapshot mode, which scripts and agents start.
        let headless = CommandLine.arguments.dropFirst().contains { $0.hasPrefix("--") } || ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil
        let mayMove = !id.isEmpty && !id.hasSuffix(".run") && !headless
        if mayMove { copySettings(from: oldBundleID, to: .standard, domain: id) }
        return folder(old: base.appending(path: oldName), new: base.appending(path: AppInfo.name), mayMove: mayMove)
    }()

    /// The old settings into the new store while it is empty. Old window frames come along; they are harmless.
    @discardableResult
    nonisolated static func copySettings(from oldDomain: String, to defaults: UserDefaults, domain: String) -> Bool {
        let old = defaults.persistentDomain(forName: oldDomain)
        guard oldDomain != domain,
              FolderMove.copiesSettings(old: old, new: defaults.persistentDomain(forName: domain)), let old else { return false }
        defaults.setPersistentDomain(old, forName: domain)
        return true
    }

    /// Copies `old` to a staging folder next to `new`, checks every file's size, then renames it to `new`. On any failure the
    /// staging folder is removed and the old folder is used.
    nonisolated static func folder(old: URL, new: URL, mayMove: Bool) -> (folder: URL, failure: Failure?) {
        let manager = FileManager.default
        guard old.standardizedFileURL != new.standardizedFileURL else { return (new, nil) }
        // Finder's .DS_Store alone leaves a folder empty.
        let newHasContent = ((try? manager.contentsOfDirectory(atPath: new.path)) ?? []).contains { $0 != ".DS_Store" }
        switch FolderMove.step(oldExists: manager.fileExists(atPath: old.path), newHasContent: newHasContent, mayMove: mayMove) {
        case .useNew: return (new, nil)
        case .useOld: return (old, nil)
        case .move: break
        }
        let staging = new.deletingLastPathComponent().appending(path: ".\(new.lastPathComponent)-moving")
        do {
            // Left by a move that stopped part way: it is ours, and only ever a copy.
            try? manager.removeItem(at: staging)
            // On APFS a copy is a clone: the models' gigabytes take no time and no space.
            try manager.copyItem(at: old, to: staging)
            if let problem = FolderMove.mismatch(original: try sizes(in: old), copy: try sizes(in: staging)) {
                throw Failure(problem)
            }
            // An empty new folder only: rmdir refuses one with anything in it.
            try? manager.removeItem(at: new.appending(path: ".DS_Store"))
            if manager.fileExists(atPath: new.path), rmdir(new.path) != 0 { throw Failure("\(new.path) is not empty") }
            try manager.moveItem(at: staging, to: new)
            return (new, nil)
        } catch {
            try? manager.removeItem(at: staging)
            return (old, Failure("Could not move your library to \(AppInfo.name)", fix: """
                Your recordings, models and settings are still in \(old.path), and \(AppInfo.name) uses them from there. \
                Check that the disk has free space and that you can open every file in that folder, then open \(AppInfo.name) again \
                to try once more. (\(error.localizedDescription))
                """))
        }
    }

    /// Every regular file's size by its path inside `folder`, hidden files too.
    nonisolated static func sizes(in folder: URL) throws -> [String: Int64] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        var errors: [Error] = []
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, errorHandler: { errors.append($1); return true })
        else { throw Failure("Could not read \(folder.path)") }
        var sizes: [String: Int64] = [:]
        let root = folder.resolvingSymlinksInPath().path + "/"
        for case let file as URL in files {
            let values = try file.resourceValues(forKeys: Set(keys))
            guard values.isRegularFile == true else { continue }
            sizes[String(file.resolvingSymlinksInPath().path.dropFirst(root.count))] = Int64(values.fileSize ?? 0)
        }
        if let error = errors.first { throw error }
        return sizes
    }
}
