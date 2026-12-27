import Foundation

/// A certificate that vouches for a brand's logo (VMC or CMC), read from its encoding because iOS
/// has no public API for these extensions. The profile is
/// https://datatracker.ietf.org/doc/draft-fetch-validation-vmc-wchuang/ section 4, and the kinds of
/// mark are in https://bimigroup.org/resources/VMC_Requirements_latest.pdf section 7.1.4.2.2.
public struct MarkCertificate: Equatable, Sendable {
    /// A Verified Mark Certificate is for a trademark or a government's mark; a Common one for a
    /// logo that is only in use, or pending, or changed from the trademark.
    public enum Kind: Equatable, Sendable { case verified, common }

    public let kind: Kind
    /// In the certificate's words, such as "Registered Mark"; nil in ones that don't say.
    public let mark: String?
    public let organization: String?
    public let issuer: String?
    public let names: [String]
    public let starts: Date
    public let expires: Date
    /// As embedded: gzipped SVG.
    public let logo: Data?
    let isForMarks: Bool
    /// It carries proof of having been published in a Certificate Transparency log.
    let isLogged: Bool
    let revocationLists: [String]
    let serial: [UInt8]
    let subjectName: [UInt8]
    let issuerName: [UInt8]
    let der: Data

    init?(_ der: Data) {
        guard let parts = DER(der)?.children, parts.count == 3 else { return nil }
        var fields = parts[0].children[...]
        if fields.first?.tag == 0xA0 { fields.removeFirst() }
        // serial, algorithm, issuer, validity, subject, key
        guard fields.count >= 6 else { return nil }
        let f = Array(fields)
        guard let starts = f[3].children.first?.date, f[3].children.count == 2, let expires = f[3].children[1].date else { return nil }
        func named(_ name: DER, _ oid: String) -> String? {
            let wanted = DER.oid(oid)
            return name.children.flatMap(\.children).map(\.children).first { $0.count == 2 && $0[0].content.elementsEqual(wanted) }?[1].text
        }
        let extensions = f.dropFirst(6).first { $0.tag == 0xA3 }?.children.first?.children ?? []
        func value(_ oid: String) -> DER? {
            let wanted = DER.oid(oid)
            return extensions.map(\.children).first { $0.first?.content.elementsEqual(wanted) == true }?.last.flatMap { DER($0.content) }
        }
        self.der = der
        self.starts = starts
        self.expires = expires
        serial = Array(f[0].content)
        issuerName = Array(f[2].whole)
        subjectName = Array(f[4].whole)
        organization = named(f[4], "2.5.4.10")
        issuer = named(f[2], "2.5.4.10")
        mark = named(f[4], "1.3.6.1.4.1.53087.1.13")
        kind = [nil, "Registered Mark", "Government Mark"].contains(mark) ? .verified : .common
        names = value("2.5.29.17")?.children.filter { $0.tag == 0x82 }.map { hostName($0.text) } ?? []
        let purpose = DER.oid("1.3.6.1.5.5.7.3.31")
        isForMarks = value("2.5.29.37")?.children.contains { $0.content.elementsEqual(purpose) } ?? false
        isLogged = value("1.3.6.1.4.1.11129.2.4.2") != nil
        revocationLists = value("2.5.29.31")?.all(0x86).map(\.text).filter { $0.lowercased().hasPrefix("http") } ?? []
        // The subject's logo (RFC 9399 section 4.1), not its issuer's or a community's.
        logo = value("1.3.6.1.5.5.7.1.12")?.children.first { $0.tag == 0xA2 }?.all(DER.Tag.ascii).map(\.text)
            .first { $0.lowercased().hasPrefix("data:image/svg+xml") }
            .flatMap { $0.split(separator: ",", maxSplits: 1).last }.flatMap { Data(base64Encoded: String($0), options: .ignoreUnknownCharacters) }
    }

    /// The certificates in a PEM file, in its order.
    static func pem(_ text: String) -> [Data] {
        text.components(separatedBy: "-----BEGIN CERTIFICATE-----").dropFirst().compactMap {
            $0.components(separatedBy: "-----END CERTIFICATE-----").first.flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
        }
    }

    /// The roots of the issuers the BIMI Group lists (https://bimigroup.org/vmc-issuers/), read
    /// December 2026. The phone's own trust store has none of them.
    public static let roots: [Data] = {
        guard let url = Bundle.module.url(forResource: "mark-roots", withExtension: "pem"), let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return pem(text)
    }()

    /// A name covers the domain with any selector, or one selector at one domain (section 5.2).
    func covers(_ domains: [String], selector: String) -> Bool {
        domains.map(hostName).contains { names.contains($0) || names.contains("\(selector)._bimi.\($0)") }
    }
}

/// The certificates an issuer has taken back (RFC 5280 section 5).
struct RevocationList {
    let signed: Signed
    let issuerName: [UInt8]
    let next: Date?
    private let serials: Set<[UInt8]>

    init?(_ data: Data) {
        guard let parts = DER(data)?.children, let signed = Signed(parts) else { return nil }
        var fields = parts[0].children[...]
        if fields.first?.tag == 0x02 { fields.removeFirst() }
        let f = Array(fields)
        // algorithm, issuer, this update, then next update and the list, which may each be missing
        guard f.count >= 3, f[2].date != nil else { return nil }
        self.signed = signed
        issuerName = Array(f[1].whole)
        next = f.dropFirst(3).first?.date
        let list = f.dropFirst(3).first { $0.tag == DER.Tag.sequence }?.children ?? []
        serials = Set(list.compactMap { $0.children.first.map { Array($0.content) } })
    }

    func contains(_ serial: [UInt8]) -> Bool { serials.contains(serial) }
}
