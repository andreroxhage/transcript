import Foundation

/// The title given to a recording before it has a transcript, kept with its audio file as an extended attribute: a file name cannot
/// hold every title ("Q1/Q2"), and the name can only follow when a run ends. It says which file name it is for, so a file renamed or
/// copied in Finder goes by its new name.
public enum RecordingTitle {
    /// Fixed, whatever the app is called later: files already carry it.
    private static let key = "com.andreroxhage.transcript.title"

    private struct Kept: Codable { let file: String, title: String }

    public static func read(_ audio: URL) -> String? {
        let size = getxattr(audio.path, key, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var data = Data(count: size)
        guard data.withUnsafeMutableBytes({ getxattr(audio.path, key, $0.baseAddress, size, 0, 0) }) == size,
              let kept = try? JSONDecoder().decode(Kept.self, from: data), kept.file == audio.lastPathComponent, !kept.title.isEmpty else { return nil }
        return kept.title
    }

    /// Nothing where the disk keeps no attributes: the title is then read from the file's name.
    public static func write(_ title: String, to audio: URL) {
        guard let data = try? JSONEncoder().encode(Kept(file: audio.lastPathComponent, title: title)) else { return }
        _ = data.withUnsafeBytes { setxattr(audio.path, key, $0.baseAddress, data.count, 0, 0) }
    }

    public static func remove(from audio: URL) { removexattr(audio.path, key, 0) }
}
