import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import TranscribeKit

/// A made-up server: each test serves its own path, so the tests can run side by side.
private final class Server: URLProtocol {
    struct Site {
        var body: Data; var honorsRange = true; var status: Int? = nil; var stallAfter: Int? = nil
        var etag: String? = nil
        /// Answers a range with a 206 that starts somewhere else.
        var rangeStart: Int? = nil
    }
    static let sites = Mutex<[String: Site]>([:])
    static let ranges = Mutex<[String: [String?]]>([:])
    static let ifRanges = Mutex<[String: [String?]]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!, path = url.path
        let range = request.value(forHTTPHeaderField: "Range")
        let ifRange = request.value(forHTTPHeaderField: "If-Range")
        Self.ranges.withLock { $0[path, default: []].append(range) }
        Self.ifRanges.withLock { $0[path, default: []].append(ifRange) }
        guard let site = Self.sites.withLock({ $0[path] }) else { return }
        // A stall happens once: the bytes stop half way until the client stops.
        if site.stallAfter != nil { Self.sites.withLock { $0[path]?.stallAfter = nil } }
        var status = site.status ?? 200
        var body = site.body
        var headers = ["Content-Length": "\(body.count)"]
        if let etag = site.etag { headers["ETag"] = etag }
        // If-Range: a validator that no longer matches gets the whole file, as RFC 9110 says.
        let current = ifRange == nil || ifRange == site.etag
        if status == 200, site.honorsRange, current, let range, var start = Int(range.dropFirst(6).dropLast()) {
            status = 206
            start = site.rangeStart ?? start
            headers["Content-Range"] = "bytes \(start)-\(site.body.count - 1)/\(site.body.count)"
            body = site.body.subdata(in: start..<site.body.count)
            headers["Content-Length"] = "\(body.count)"
        }
        if status >= 300 { body = Data("nope".utf8); headers["Content-Length"] = "4" }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!,
                            cacheStoragePolicy: .notAllowed)
        if let stall = site.stallAfter {
            client?.urlProtocol(self, didLoad: body.prefix(stall))
            return
        }
        client?.urlProtocol(self, didLoad: body.prefix(body.count / 2))
        client?.urlProtocol(self, didLoad: body.dropFirst(body.count / 2))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static func serve(_ site: Site) -> URL {
        let path = "/\(UUID().uuidString).bin"
        sites.withLock { $0[path] = site }
        return URL(string: "https://models.test\(path)")!
    }

    static func ranges(_ url: URL) -> [String?] { ranges.withLock { $0[url.path] ?? [] } }
    static func ifRanges(_ url: URL) -> [String?] { ifRanges.withLock { $0[url.path] ?? [] } }
    static func change(_ url: URL, to site: Site) { sites.withLock { $0[url.path] = site } }

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Server.self]
        return configuration
    }
}

private let model = Data((0..<10_000).map { UInt8($0 % 251) })
private func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

private func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "ModelDownloadTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func fetch(_ url: URL, to destination: URL, sha256 expected: String = sha256(model)) async throws {
    try await ModelDownload.file(from: url, to: destination, sha256: expected, configuration: Server.configuration) { _ in }
}

@Test func aFreshDownloadLandsTheWholeFileAndAsksForNoRange() async throws {
    let url = Server.serve(.init(body: model))
    let destination = try folder().appending(path: "m.bin")
    try await fetch(url, to: destination)
    #expect(try Data(contentsOf: destination) == model)
    #expect(Server.ranges(url) == [nil])
    #expect(!FileManager.default.fileExists(atPath: ModelDownload.partial(for: destination).path))
}

@Test func aDownloadStoppedHalfWayResumesFromItsPartialFile() async throws {
    let url = Server.serve(.init(body: model, stallAfter: 4_000))
    let destination = try folder().appending(path: "m.bin")
    let (started, didStart) = AsyncStream.makeStream(of: Void.self)
    let stopped = Task {
        try await ModelDownload.file(from: url, to: destination, sha256: sha256(model), configuration: Server.configuration) { _ in
            didStart.yield()
        }
    }
    for await _ in started { break }
    stopped.cancel()
    await #expect(throws: (any Error).self) { try await stopped.value }
    #expect(!FileManager.default.fileExists(atPath: destination.path))
    #expect(try Data(contentsOf: ModelDownload.partial(for: destination)) == model.prefix(4_000))

    try await fetch(url, to: destination)
    #expect(Server.ranges(url) == [nil, "bytes=4000-"])
    #expect(try Data(contentsOf: destination) == model)
    #expect(!FileManager.default.fileExists(atPath: ModelDownload.partial(for: destination).path))
}

@Test func aServerThatIgnoresTheRangeStartsTheFileOver() async throws {
    let url = Server.serve(.init(body: model, honorsRange: false))
    let destination = try folder().appending(path: "m.bin")
    #expect(ModelDownload.fetched(for: destination) == 0)
    try model.prefix(3_000).write(to: ModelDownload.partial(for: destination))
    #expect(ModelDownload.fetched(for: destination) == 3_000)
    try await fetch(url, to: destination)
    #expect(Server.ranges(url) == ["bytes=3000-"])
    #expect(try Data(contentsOf: destination) == model)
}

@Test func aFailureStatusLandsNothing() async throws {
    let url = Server.serve(.init(body: model, status: 404))
    let destination = try folder().appending(path: "m.bin")
    await #expect(throws: ModelDownload.Failure.status(404)) { try await fetch(url, to: destination) }
    #expect(!FileManager.default.fileExists(atPath: destination.path))
}

@Test func aWholePartialLeftByAQuitWhileHashingLandsOnTheNextTry() async throws {
    // The app quit after the last byte, before the hash: the range asked for starts past the end, and the server says 416.
    let url = Server.serve(.init(body: model, status: 416))
    let destination = try folder().appending(path: "m.bin")
    try model.write(to: ModelDownload.partial(for: destination))
    try await fetch(url, to: destination)
    #expect(try Data(contentsOf: destination) == model)
    #expect(!FileManager.default.fileExists(atPath: ModelDownload.partial(for: destination).path))
}

@Test func aRangeTheServerCannotServeOnAWrongPartialDropsItSoTryAgainStartsClean() async throws {
    var longer = model
    longer.append(1)
    let url = Server.serve(.init(body: model, status: 416))
    let destination = try folder().appending(path: "m.bin")
    try longer.write(to: ModelDownload.partial(for: destination))
    await #expect(throws: ModelDownload.Failure.mismatch) { try await fetch(url, to: destination) }
    #expect(!FileManager.default.fileExists(atPath: destination.path))
    #expect(!FileManager.default.fileExists(atPath: ModelDownload.partial(for: destination).path))
}

@Test func aFileWhoseHashIsWrongIsRefusedAndDeleted() async throws {
    var tampered = model
    tampered[5_000] ^= 1
    let url = Server.serve(.init(body: tampered))
    let destination = try folder().appending(path: "m.bin")
    await #expect(throws: ModelDownload.Failure.mismatch) { try await fetch(url, to: destination) }
    #expect(!FileManager.default.fileExists(atPath: destination.path))
    #expect(!FileManager.default.fileExists(atPath: ModelDownload.partial(for: destination).path))
}

@Test func theHashMayBeWrittenInCapitals() async throws {
    let url = Server.serve(.init(body: model))
    let destination = try folder().appending(path: "m.bin")
    try await fetch(url, to: destination, sha256: sha256(model).uppercased())
    #expect(try Data(contentsOf: destination) == model)
}

@Test func aResumeAsksForTheSameFileItStartedAndStartsOverWhenItChanged() async throws {
    let url = Server.serve(.init(body: model, stallAfter: 4_000, etag: "\"one\""))
    let destination = try folder().appending(path: "m.bin")
    let (started, didStart) = AsyncStream.makeStream(of: Void.self)
    let stopped = Task {
        try await ModelDownload.file(from: url, to: destination, sha256: sha256(model), configuration: Server.configuration) { _ in
            didStart.yield()
        }
    }
    for await _ in started { break }
    stopped.cancel()
    _ = try? await stopped.value
    #expect(ModelDownload.fetched(for: destination) == 4_000)

    // The publisher changed the file between the two tries: the server sends the new one whole, and nothing is stitched.
    let changed = Data(model.reversed())
    Server.change(url, to: .init(body: changed, etag: "\"two\""))
    try await fetch(url, to: destination, sha256: sha256(changed))
    #expect(Server.ranges(url) == [nil, "bytes=4000-"])
    #expect(Server.ifRanges(url) == [nil, "\"one\""])
    #expect(try Data(contentsOf: destination) == changed)
}

@Test func aRangeThatStartsSomewhereElseStartsTheFileOver() async throws {
    let url = Server.serve(.init(body: model, rangeStart: 1_000))
    let destination = try folder().appending(path: "m.bin")
    try model.prefix(3_000).write(to: ModelDownload.partial(for: destination))
    try await fetch(url, to: destination)
    #expect(Server.ranges(url) == ["bytes=3000-", nil])
    #expect(try Data(contentsOf: destination) == model)
}

@Test func aWrongFileSaysWhatHappenedAndWhatToDo() {
    #expect(ModelDownload.Failure.mismatch.words
        == "The file that arrived is not the one Transcript expects, so it was deleted. Download it again.")
    #expect(ModelDownload.Failure.status(404).words == "The server answered 404. Download it again.")
    #expect(ModelDownload.Failure.incomplete.words == "The download ended before the whole file arrived. Download it again.")
}

@Test func theVoiceActivityModelHasItsAddressAtAFixedCommit() {
    #expect(VoiceModel.silero.file == "silero-vad.bin")
    #expect(VoiceModel.silero.url == URL(string:
        "https://huggingface.co/ggml-org/whisper-vad/resolve/9ffd54a1e1ee413ddf265af9913beaf518d1639b/ggml-silero-v6.2.0.bin"))
    #expect(VoiceModel.silero.bytes == 885_098)
    #expect(VoiceModel.silero.sha256 == "2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987")
}
