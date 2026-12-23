import Foundation
import Synchronization
import Testing
@testable import TranscribeKit

/// A made-up server: each test serves its own path, so the tests can run side by side.
private final class Server: URLProtocol {
    struct Site { var body: Data; var honorsRange = true; var status: Int? = nil; var stallAfter: Int? = nil }
    static let sites = Mutex<[String: Site]>([:])
    static let ranges = Mutex<[String: [String?]]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!, path = url.path
        let range = request.value(forHTTPHeaderField: "Range")
        Self.ranges.withLock { $0[path, default: []].append(range) }
        guard let site = Self.sites.withLock({ $0[path] }) else { return }
        // A stall happens once: the bytes stop half way until the client stops.
        if site.stallAfter != nil { Self.sites.withLock { $0[path]?.stallAfter = nil } }
        var status = site.status ?? 200
        var body = site.body
        var headers = ["Content-Length": "\(body.count)"]
        if status == 200, site.honorsRange, let range, let start = Int(range.dropFirst(6).dropLast()) {
            status = 206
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

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Server.self]
        return configuration
    }
}

private let model = Data((0..<10_000).map { UInt8($0 % 251) })

private func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "ModelDownloadTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func fetch(_ url: URL, to destination: URL) async throws {
    try await ModelDownload.file(from: url, to: destination, configuration: Server.configuration) { _ in }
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
        try await ModelDownload.file(from: url, to: destination, configuration: Server.configuration) { _ in didStart.yield() }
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

@Test func aRangeTheServerCannotServeDropsThePartialSoTryAgainStartsClean() async throws {
    let url = Server.serve(.init(body: model, status: 416))
    let destination = try folder().appending(path: "m.bin")
    try model.write(to: ModelDownload.partial(for: destination))
    await #expect(throws: ModelDownload.Failure.status(416)) { try await fetch(url, to: destination) }
    #expect(!FileManager.default.fileExists(atPath: destination.path))
    #expect(!FileManager.default.fileExists(atPath: ModelDownload.partial(for: destination).path))
}

@Test func theVoiceActivityModelHasItsAddress() {
    #expect(VoiceModel.silero.file == "silero-vad.bin")
    #expect(VoiceModel.silero.url == URL(string: "https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin"))
    #expect(VoiceModel.silero.bytes == 885_098)
}
