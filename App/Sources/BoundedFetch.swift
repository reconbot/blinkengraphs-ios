import Foundation

extension URLSession {
    /// Reads a file as it arrives and gives up past `limit`, since a server can send until the memory is
    /// full (ADR 0047). The body of anything but a 200 is left unread.
    func file(from url: URL, limit: Int = 1 << 20, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> (status: Int, body: Data) {
        let (bytes, response) = try await bytes(from: url, delegate: delegate)
        defer { bytes.task.cancel() }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { return (status, Data()) }
        var body = Data()
        for try await byte in bytes {
            guard body.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            body.append(byte)
        }
        return (status, body)
    }
}
