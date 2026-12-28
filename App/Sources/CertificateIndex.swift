#if os(iOS)
import CertificateNames
import Foundation
import Lookups

/// Reads the spec's certificate index files (ADR 0049).
enum CertificateIndex {
    /// The spec's `certificate_names` in lookups/checks.json.
    private static let server = URL(string: "https://d37sbxc5x7y74r.cloudfront.net/")!
    private static let blocks = 16

    private static let session = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    /// Nil when it didn't answer, or with something that isn't the index.
    static func names(under domain: String) async -> CertificateNames? {
        try? await CertificateNames.search(domain, blocks: blocks, read: read)
    }

    @Sendable private static func read(_ path: String, _ range: Range<Int>?) async throws -> Data {
        let sent = LookupLog.send("GET \(server.absoluteString)\(path)" + (range.map { " bytes \($0.lowerBound)-\($0.upperBound - 1)" } ?? ""))
        do {
            let data = try await fetch(path, range)
            sent?.reply("\(data.count) bytes")
            return data
        } catch {
            sent?.reply("Failed: \(error.localizedDescription) (\((error as NSError).code))")
            throw error
        }
    }

    private static func fetch(_ path: String, _ range: Range<Int>?) async throws -> Data {
        guard let url = URL(string: path, relativeTo: server), url.host() == server.host(), url.scheme == "https" else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        if let range { request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range") }
        let (bytes, response) = try await session.bytes(for: request)
        // A server that ignores the range would send the whole file, which can be gigabytes.
        guard let http = response as? HTTPURLResponse, http.statusCode == (range == nil ? 200 : 206) else { throw URLError(.badServerResponse) }
        let limit = range?.count ?? 65_536
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}
#endif
