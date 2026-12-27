import Foundation

/// An HTTP/1.1 reply as it arrives (RFC 9112), from any web server a stranger runs. Nothing in it is trusted: not
/// its lengths, and not that it ever ends (ADR 0047).
public struct WebReply: Sendable {
    /// Not HTTP, headers without end, or a body cut short.
    public struct Malformed: Error {}

    /// The most its headers and its chunks' own lines may take.
    static let mostOverhead = 1 << 16

    public private(set) var status = 0
    /// Names in lower case; one sent twice has both values, as RFC 9110 section 5.3 joins them.
    public private(set) var headers: [String: String] = [:]
    /// The names of the cookies it set.
    public private(set) var cookies: [String] = []
    public private(set) var body: [UInt8] = []
    /// Whether the headers are all in.
    public private(set) var hasHeaders = false
    public private(set) var isComplete = false
    /// The body is longer than the limit, and is kept up to there.
    public private(set) var isCut = false

    private enum Next { case headers, size, data(Int), dataEnd, trailer, untilClosed }
    private var next = Next.headers
    private var line: [UInt8] = [], lines: [[UInt8]] = []
    private var overhead = 0
    private let limit: Int, bodiless: Bool

    /// `bodiless`: the request was a HEAD, so a length says nothing about what follows.
    public init(limit: Int, bodiless: Bool = false) {
        self.limit = limit
        self.bodiless = bodiless
    }

    public mutating func append(_ bytes: some Collection<UInt8>) throws(Malformed) {
        var rest = bytes[...]
        while !isComplete, !rest.isEmpty {
            switch next {
            case .data(let left):
                let taken = rest.prefix(left)
                keep(taken)
                rest = rest.dropFirst(taken.count)
                // Subtracted, since a length may be as large as an Int goes.
                if left > taken.count { next = .data(left - taken.count) } else if chunked { next = .dataEnd } else { isComplete = true }
            case .untilClosed:
                keep(rest)
                rest = rest.dropFirst(rest.count)
            case .headers, .size, .dataEnd, .trailer:
                let end = rest.firstIndex(of: 10), piece = rest[..<(end ?? rest.endIndex)]
                overhead += piece.count + 1
                guard overhead <= Self.mostOverhead else { throw Malformed() }
                line += piece
                guard let end else { return }
                rest = rest[rest.index(after: end)...]
                if line.last == 13 { line.removeLast() }
                let whole = line
                line = []
                try read(whole)
            }
        }
    }

    /// The server closed the connection, which is how a body without a length ends.
    public mutating func close() throws(Malformed) {
        if case .untilClosed = next { isComplete = true }
        if !isComplete { throw Malformed() }
    }

    private var chunked: Bool { headers["transfer-encoding"]?.lowercased().contains("chunked") == true }

    private mutating func keep(_ bytes: some Collection<UInt8>) {
        body += bytes.prefix(limit - body.count)
        if body.count == limit { (isCut, isComplete) = (true, true) }
    }

    private mutating func read(_ line: [UInt8]) throws(Malformed) {
        switch next {
        case .headers:
            guard line.isEmpty else { return lines.append(line) }
            try readHeaders()
        case .size:
            let digits = String(decoding: line, as: UTF8.self).prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces)
            guard let size = Int(digits, radix: 16), size >= 0 else { throw Malformed() }
            next = size == 0 ? .trailer : .data(size)
        case .dataEnd:
            guard line.isEmpty else { throw Malformed() }
            next = .size
        case .trailer: isComplete = line.isEmpty
        case .data, .untilClosed: break
        }
    }

    private mutating func readHeaders() throws(Malformed) {
        let start = String(decoding: lines.first ?? [], as: UTF8.self).split(separator: " ", maxSplits: 2)
        guard start.count > 1, start[0].hasPrefix("HTTP/1."), let status = Int(start[1]), (100...999).contains(status) else { throw Malformed() }
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: 58) else { continue }
            let name = String(decoding: line[..<colon], as: UTF8.self).lowercased()
            let value = String(decoding: line[(colon + 1)...], as: UTF8.self).trimmingCharacters(in: .whitespaces)
            if name == "set-cookie" { cookies.append(String(value.prefix { $0 != "=" && $0 != ";" })) }
            if headers[name] == nil { headers[name] = value } else { headers[name]! += ", " + value }
        }
        lines = []
        // An interim reply; the real one follows.
        if status < 200 {
            (headers, cookies) = ([:], [])
            return
        }
        self.status = status
        hasHeaders = true
        if bodiless || status == 204 || status == 304 {
            isComplete = true
        } else if chunked {
            next = .size
        } else if let length = headers["content-length"] {
            guard let length = Int(length), length >= 0 else { throw Malformed() }
            next = .data(length)
            isComplete = length == 0
        } else {
            next = .untilClosed
        }
    }
}
