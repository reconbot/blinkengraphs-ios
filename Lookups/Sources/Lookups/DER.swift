import Foundation

/// One element of a certificate's encoding (X.690 DER). Only definite lengths, as DER demands, and
/// nothing read past the end, since the bytes come from whoever runs the web server.
struct DER {
    let tag: UInt8
    let content: ArraySlice<UInt8>
    /// With its tag and length, which is what a signature covers.
    let whole: ArraySlice<UInt8>

    init?(_ bytes: ArraySlice<UInt8>) {
        guard bytes.count >= 2 else { return nil }
        var at = bytes.startIndex + 2
        var length = Int(bytes[bytes.startIndex + 1])
        if length >= 0x80 {
            let size = length & 0x7F
            guard (1...4).contains(size), bytes.endIndex - at >= size else { return nil }
            length = bytes[at..<at + size].reduce(0) { $0 << 8 | Int($1) }
            at += size
        }
        guard bytes.endIndex - at >= length else { return nil }
        tag = bytes[bytes.startIndex]
        content = bytes[at..<at + length]
        whole = bytes[bytes.startIndex..<at + length]
    }

    init?(_ data: Data) { self.init([UInt8](data)[...]) }

    /// What a constructed element holds, up to the first thing that isn't an element.
    var children: [DER] {
        guard tag & 0x20 != 0 else { return [] }
        return Self.sequence(content)
    }

    static func sequence(_ bytes: ArraySlice<UInt8>) -> [DER] {
        var rest = bytes, found: [DER] = []
        while let next = DER(rest) {
            found.append(next)
            rest = rest[next.whole.endIndex...]
        }
        return found
    }

    /// Every element of a kind, however deep.
    func all(_ wanted: UInt8, depth: Int = 0) -> [DER] {
        if tag == wanted { return [self] }
        return depth < 12 ? children.flatMap { $0.all(wanted, depth: depth + 1) } : []
    }

    var text: String { String(decoding: content, as: UTF8.self) }

    /// UTCTime or GeneralizedTime, in the forms RFC 5280 section 4.1.2.5 allows.
    var date: Date? {
        guard tag == 0x17 || tag == 0x18, content.last == UInt8(ascii: "Z") else { return nil }
        let digits = content.dropLast().compactMap { (48...57).contains($0) ? Int($0) - 48 : nil }
        let long = tag == 0x18
        guard digits.count == content.count - 1, digits.count == (long ? 14 : 12) else { return nil }
        let pairs = stride(from: 0, to: digits.count, by: 2).map { digits[$0] * 10 + digits[$0 + 1] }
        let year = long ? pairs[0] * 100 + pairs[1] : pairs[0] + (pairs[0] < 50 ? 2000 : 1900)
        let rest = pairs.suffix(5).map { $0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(year: year, month: rest[0], day: rest[1], hour: rest[2], minute: rest[3], second: rest[4]))
    }

    enum Tag {
        static let bits: UInt8 = 0x03, octets: UInt8 = 0x04, oid: UInt8 = 0x06, ascii: UInt8 = 0x16, sequence: UInt8 = 0x30
    }

    /// Of a certificate (RFC 5280 section 4.1): serial, algorithm, issuer, validity, subject, key, then what is optional.
    var certificateFields: [DER]? {
        let parts = children
        guard parts.count == 3 else { return nil }
        let fields = parts[0].children, known = fields.first?.tag == 0xA0 ? Array(fields.dropFirst()) : fields
        return known.count >= 6 ? known : nil
    }

    static func certificateExtension(_ oid: String, in fields: [DER]) -> DER? {
        let wanted = Self.oid(oid), extensions = fields.dropFirst(6).first { $0.tag == 0xA3 }?.children.first?.children ?? []
        return extensions.map(\.children).first { $0.first?.content.elementsEqual(wanted) == true }?.last.flatMap { DER($0.content) }
    }

    /// The host names a certificate is for (section 4.2.1.6).
    static func hostNames(in fields: [DER]) -> [String] {
        certificateExtension("2.5.29.17", in: fields)?.children.filter { $0.tag == 0x82 }.map { hostName($0.text) } ?? []
    }

    /// `1.3.6.1` as it is encoded.
    static func oid(_ dotted: String) -> [UInt8] {
        let arcs = dotted.split(separator: ".").compactMap { UInt64($0) }
        return ([arcs[0] * 40 + arcs[1]] + arcs.dropFirst(2)).flatMap { arc -> [UInt8] in
            var out = [UInt8(arc & 0x7F)], rest = arc >> 7
            while rest > 0 {
                out.insert(UInt8(rest & 0x7F) | 0x80, at: 0)
                rest >>= 7
            }
            return out
        }
    }
}

/// A signature, and exactly the bytes it covers.
public struct Signed: Equatable, Sendable {
    public enum Algorithm: Equatable, Sendable, CaseIterable {
        case rsa256, rsa384, rsa512, ecdsa256, ecdsa384, ecdsa512

        var oid: [UInt8] {
            switch self {
            case .rsa256: DER.oid("1.2.840.113549.1.1.11")
            case .rsa384: DER.oid("1.2.840.113549.1.1.12")
            case .rsa512: DER.oid("1.2.840.113549.1.1.13")
            case .ecdsa256: DER.oid("1.2.840.10045.4.3.2")
            case .ecdsa384: DER.oid("1.2.840.10045.4.3.3")
            case .ecdsa512: DER.oid("1.2.840.10045.4.3.4")
            }
        }
    }

    public let algorithm: Algorithm
    public let body: Data
    public let signature: Data

    /// The shape certificates and revocation lists share: a body, an algorithm, a signature.
    init?(_ parts: [DER]) {
        guard parts.count == 3, let used = parts[1].children.first?.content, parts[2].tag == DER.Tag.bits, parts[2].content.first == 0,
              let algorithm = Algorithm.allCases.first(where: { $0.oid.elementsEqual(used) }) else { return nil }
        self.algorithm = algorithm
        body = Data(parts[0].whole)
        signature = Data(parts[2].content.dropFirst())
    }
}
