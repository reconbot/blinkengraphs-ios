import Foundation

public enum RecordType: UInt16, Sendable, CaseIterable {
    case a = 1, ns = 2, cname = 5, soa = 6, ptr = 12, mx = 15, txt = 16, aaaa = 28, srv = 33, dnskey = 48, spf = 99, caa = 257
}

public struct Record: Equatable, Sendable {
    public enum Value: Hashable, Sendable {
        case address(String)
        /// What an NS, CNAME or PTR record points to.
        case host(String)
        case mail(preference: UInt16, host: String)
        case text(String)
        case authority(primary: String, serial: UInt32)
        case issuer(tag: String, value: String)
        case service(priority: UInt16, port: UInt16, host: String)
        /// A DNSSEC key, which only has to be there.
        case key

        /// As the app shows it.
        public var shown: String {
            switch self {
            case .address(let s), .host(let s): s
            case .text(let s): s.printable(4096, lines: 1)
            case .mail(let preference, let host): host.isEmpty ? "Takes no mail" : "\(preference) \(host)"
            case .authority(let primary, let serial): "\(primary), version \(serial)"
            case .issuer(let tag, let value): "\(tag) \(value)".printable(1024)
            case .service(_, let port, let host): "\(host):\(port)"
            case .key: "DNSSEC key"
            }
        }
    }

    /// Lowercased, without the root dot.
    public let name: String
    public let type: RecordType
    public let ttl: UInt32
    public let value: Value

    public init(name: String, type: RecordType, ttl: UInt32, value: Value) {
        self.name = name; self.type = type; self.ttl = ttl; self.value = value
    }

    /// From one record's data as dnssd hands it over, its names uncompressed.
    public init?(name: String, type: UInt16, ttl: UInt32, data: [UInt8]) {
        self.init(name: name, type: type, ttl: ttl, message: data, data: 0..<data.count)
    }

    fileprivate init?(name: String, type: UInt16, ttl: UInt32, message: [UInt8], data: Range<Int>) {
        guard let type = RecordType(rawValue: type) else { return nil }
        var reader = Reader(message, at: data.lowerBound, end: data.upperBound)
        let value: Value? = switch type {
        case .a: reader.bytes(4).map { .address($0.map(String.init).joined(separator: ".")) }
        case .aaaa: reader.bytes(16).map { .address(Self.ipv6($0)) }
        case .ns, .cname, .ptr: reader.name().map { .host($0) }
        case .mx: reader.u16().flatMap { p in reader.name().map { .mail(preference: p, host: $0) } }
        case .dnskey: .key
        case .txt, .spf: reader.strings().map { .text($0) }
        case .soa: reader.name().flatMap { primary in
            reader.name().flatMap { _ in reader.u32() }.map { .authority(primary: primary, serial: $0) }
        }
        case .caa: reader.caa()
        case .srv: reader.u16().flatMap { priority in
            reader.u16().flatMap { _ in reader.u16() }.flatMap { port in
                reader.name().map { .service(priority: priority, port: port, host: $0) }
            }
        }
        }
        guard let value else { return nil }
        self.init(name: hostName(name), type: type, ttl: ttl, value: value)
    }

    /// RFC 5952: the longest run of two or more zero groups, the first of equals, becomes `::`.
    static func ipv6(_ b: [UInt8]) -> String {
        let groups = stride(from: 0, to: 16, by: 2).map { UInt16(b[$0]) << 8 | UInt16(b[$0 + 1]) }
        var best = 0..<0, i = 0
        while i < 8 {
            var j = i
            while j < 8, groups[j] == 0 { j += 1 }
            if j - i > max(best.count, 1) { best = i..<j }
            i = max(j, i + 1)
        }
        let hex = groups.map { String($0, radix: 16) }
        if best.isEmpty { return hex.joined(separator: ":") }
        return hex[..<best.lowerBound].joined(separator: ":") + "::" + hex[best.upperBound...].joined(separator: ":")
    }
}

/// Lowercased, without the root dot.
func hostName(_ s: String) -> String {
    let s = s.lowercased()
    return s.hasSuffix(".") ? String(s.dropLast()) : s
}

/// One DNS message (RFC 1035), for asking a domain's own name servers, which the OS resolver can't do.
public struct DNSReply: Equatable, Sendable {
    public let code: UInt8
    /// The server speaks for the zone; one that doesn't is lame.
    public let authoritative: Bool
    /// A resolver checked its DNSSEC signatures, and they hold.
    public let authentic: Bool
    /// Cut to fit a datagram: ask again over TCP.
    public let truncated: Bool
    public let answers: [Record]
    public let authority: [Record]

    /// Nil unless it is a whole reply to `id`.
    public init?(_ message: [UInt8], id: UInt16) {
        var r = Reader(message, at: 0, end: message.count)
        guard r.u16() == id, let flags = r.u16(), flags & 0x8000 != 0,
              let questions = r.u16(), let answers = r.u16(), let authority = r.u16(), r.u16() != nil else { return nil }
        code = UInt8(flags & 0xF)
        authoritative = flags & 0x0400 != 0
        truncated = flags & 0x0200 != 0
        authentic = flags & 0x0020 != 0
        for _ in 0..<questions { guard r.name() != nil, r.bytes(4) != nil else { return nil } }
        var sections: [[Record]] = []
        for count in [answers, authority] {
            var records: [Record] = []
            for _ in 0..<count {
                guard let name = r.name(), let type = r.u16(), r.u16() != nil, let ttl = r.u32(), let length = r.u16() else {
                    // A truncated message may stop inside a record; what came before it stands.
                    if truncated { break }
                    return nil
                }
                let start = r.at
                guard r.bytes(Int(length)) != nil else {
                    if truncated { break }
                    return nil
                }
                if let record = Record(name: name, type: type, ttl: ttl, message: message, data: start..<r.at) { records.append(record) }
            }
            sections.append(records)
        }
        self.answers = sections[0]
        self.authority = sections[1]
    }

    public static func query(id: UInt16, name: String, type: RecordType) -> [UInt8]? { query(id: id, Question(name, type)) }

    /// Nil for a name DNS can't carry.
    public static func query(id: UInt16, _ question: Question) -> [UInt8]? {
        let name = question.name, type = question.type
        // RD, then AD, which asks a resolver to say whether it checked (RFC 6840 section 5.7), and CD.
        let flags: (UInt8, UInt8) = (question.recursive ? 0x01 : 0, (question.recursive ? 0x20 : 0) | (question.unchecked ? 0x10 : 0))
        let labels = hostName(name).split(separator: ".", omittingEmptySubsequences: false)
        guard labels.allSatisfy({ (1...63).contains($0.utf8.count) }), name.utf8.count <= 253 else { return nil }
        var out: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xFF), flags.0, flags.1, 0, 1, 0, 0, 0, 0, 0, 0]
        for label in labels { out.append(UInt8(label.utf8.count)); out += Array(label.utf8) }
        return out + [0, UInt8(type.rawValue >> 8), UInt8(type.rawValue & 0xFF), 0, 1]
    }
}

private struct Reader {
    let message: [UInt8]
    var at: Int
    let end: Int

    init(_ message: [UInt8], at: Int, end: Int) { self.message = message; self.at = at; self.end = end }

    mutating func bytes(_ n: Int) -> [UInt8]? {
        guard at + n <= end else { return nil }
        defer { at += n }
        return Array(message[at..<at + n])
    }

    mutating func u16() -> UInt16? { bytes(2).map { UInt16($0[0]) << 8 | UInt16($0[1]) } }
    mutating func u32() -> UInt32? { bytes(4).map { $0.reduce(0) { $0 << 8 | UInt32($1) } } }

    mutating func name() -> String? {
        var labels: [String] = [], from = at, after: Int?, size = 1
        // A pointer may only go backwards, so a loop can't be followed.
        while from < message.count {
            let length = Int(message[from])
            if length == 0 {
                at = after ?? from + 1
                return hostName(labels.joined(separator: "."))
            }
            if length & 0xC0 == 0xC0 {
                guard from + 1 < message.count else { return nil }
                let to = (length & 0x3F) << 8 | Int(message[from + 1])
                guard to < from else { return nil }
                after = after ?? from + 2
                from = to
            } else {
                size += 1 + length
                // Section 2.3.4. Pointers let a short message spell far longer names, thousands of times over.
                guard length < 64, from + 1 + length <= message.count, size <= 255 else { return nil }
                labels.append(Self.label(message[from + 1..<from + 1 + length]))
                from += 1 + length
            }
        }
        return nil
    }

    /// A label may hold any byte; one that doesn't print would only disguise the name.
    private static func label(_ bytes: ArraySlice<UInt8>) -> String {
        if bytes.allSatisfy({ (0x21...0x7E).contains($0) }) { return String(decoding: bytes, as: UTF8.self) }
        return String(String.UnicodeScalarView(String(decoding: bytes, as: UTF8.self).unicodeScalars.map {
            switch $0.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .spaceSeparator, .unassigned, .privateUse: "\u{FFFD}"
            default: $0
            }
        }))
    }

    /// A TXT record's strings, joined with nothing between, as SPF, DKIM and DMARC all read them.
    mutating func strings() -> String? {
        var out: [UInt8] = []
        while at < end {
            guard let n = bytes(1), let s = bytes(Int(n[0])) else { return nil }
            out += s
        }
        return String(decoding: out, as: UTF8.self)
    }

    mutating func caa() -> Record.Value? {
        guard bytes(1) != nil, let n = bytes(1), let tag = bytes(Int(n[0])), let value = bytes(end - at) else { return nil }
        return .issuer(tag: String(decoding: tag, as: UTF8.self).lowercased(), value: String(decoding: value, as: UTF8.self))
    }
}
