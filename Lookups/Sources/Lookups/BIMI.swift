import Foundation

/// The logo a domain asks inboxes to show beside its mail, and whether they would: BIMI
/// (https://datatracker.ietf.org/doc/draft-brand-indicators-for-message-identification/, revision 15).
public struct BIMI: Equatable, Sendable {
    public enum Reading: Equatable, Sendable {
        case found(BIMI)
        case none
        /// The domain says it takes no part. `perSender`: except for some of its addresses.
        case declined(record: String, perSender: Bool)
        /// Two records count as none (section 7.2).
        case several(at: String)
        /// No logo is named, or an address isn't an `https` one.
        case badRecord(String)
        case unanswered
    }

    /// Why DMARC keeps every inbox from showing the logo (section 7.1).
    public enum Gap: Equatable, Sendable { case missing, noAction, subdomains, partial }

    public enum Logo: Equatable, Sendable { case read(BrandLogo), failed(MTASTS.Failure) }

    public enum Evidence: Equatable, Sendable {
        /// The record names no certificate. Some inboxes show the logo anyway.
        case none
        case failed(MTASTS.Failure)
        case read(MarkCertificate, [Fault], Revocation)
    }

    public enum Fault: Equatable, Sendable {
        case revoked, expired, notYetValid
        /// Its signatures don't lead to an issuer of such certificates.
        case untrusted
        case notForMarks
        case wrongDomain
        case noLogo
        /// The logo it vouches for breaks the profile.
        case badLogo
        /// It vouches for another logo than the one the record names.
        case otherLogo
        /// No proof that it was published, which the profile demands.
        case unlogged
    }

    public enum Revocation: Equatable, Sendable { case clear, revoked, unknown }

    public let record: String
    /// The domain whose record it is: the one asked about, or the one above it.
    public let from: String
    public let gap: Gap?
    public let logo: Logo
    public let evidence: Evidence

    /// What of the checks needs a network, or the system's cryptography.
    public struct Tools: Sendable {
        public enum File: Sendable { case data(Data), failed(MTASTS.Failure) }
        let fetch: @Sendable (String) async -> File
        let revocationList: @Sendable (String) async -> Data?
        let unzip: @Sendable (Data) -> Data?
        /// Whether a chain, its own certificate first, leads to one of `MarkCertificate.roots` on a day.
        let holds: @Sendable ([Data], Date) -> Bool
        /// Whether the holder of a certificate signed something.
        let signed: @Sendable (Data, Signed) -> Bool

        public init(fetch: @escaping @Sendable (String) async -> File, revocationList: @escaping @Sendable (String) async -> Data?,
                    unzip: @escaping @Sendable (Data) -> Data?, holds: @escaping @Sendable ([Data], Date) -> Bool,
                    signed: @escaping @Sendable (Data, Signed) -> Bool) {
            self.fetch = fetch; self.revocationList = revocationList; self.unzip = unzip; self.holds = holds; self.signed = signed
        }
    }

    static let selector = "default"

    /// Without a message there is no `BIMI-Selector` header or sender, so only the default record is read.
    public static func read(_ domain: String, dmarc: DMARC.Reading, now: Date, ask: Ask, tools: Tools) async -> Reading {
        let domain = hostName(domain)
        // DMARC found its record at the Organizational Domain when the domain has none of its own.
        var places = [domain]
        if case .found(let d) = dmarc, d.from != domain { places.append(d.from) }
        for place in places {
            let answer = await ask("\(selector)._bimi.\(place)", .txt)
            guard answer != .failed else { return .unanswered }
            let records = answer.texts.filter { let t = tags($0).first; return t?.name == "v" && t?.value == "BIMI1" }
            guard records.count < 2 else { return .several(at: place) }
            guard let record = records.first else { continue }
            let fields = tags(record)
            func value(_ name: String) -> String? { fields.first { $0.name == name }?.value }
            let logo = value("l"), evidence = value("a") ?? ""
            if logo == "", evidence.isEmpty { return .declined(record: record, perSender: value("lps") != nil) }
            guard let logo, isAddress(logo), evidence.isEmpty || isAddress(evidence) else { return .badRecord(record) }
            return .found(await check(record, from: place, places: places, logo: logo, evidence: evidence, gap: gap(dmarc), now: now, tools: tools))
        }
        return .none
    }

    private static func isAddress(_ s: String) -> Bool {
        guard let url = URL(string: s), url.scheme?.lowercased() == "https", let host = url.host else { return false }
        return host.contains(".")
    }

    static func gap(_ dmarc: DMARC.Reading) -> Gap? {
        guard case .found(let d) = dmarc else { return dmarc == .unanswered ? nil : .missing }
        let fields = tags(d.record)
        func value(_ name: String) -> String? { fields.first { $0.name == name }?.value.lowercased() }
        if d.policy == .none { return .noAction }
        if value("sp") == "none" { return .subdomains }
        // RFC 9989 dropped `pct`, but the BIMI draft still goes by it.
        if d.policy == .quarantine, let pct = value("pct"), pct != "100" { return .partial }
        return nil
    }

    private static func check(_ record: String, from: String, places: [String], logo: String, evidence: String, gap: Gap?, now: Date, tools: Tools) async -> BIMI {
        async let picture = tools.fetch(logo)
        async let proof = evidence.isEmpty ? nil : tools.fetch(evidence)
        let svg: Data?, reading: Logo
        switch await picture {
        case .data(let data):
            svg = plain(data, tools)
            reading = .read(BrandLogo(svg ?? Data()))
        case .failed(let why): (svg, reading) = (nil, .failed(why))
        }
        let judged: Evidence
        switch await proof {
        case nil: judged = .none
        case .failed(let why)?: judged = .failed(why)
        case .data(let data)?: judged = await judge(MarkCertificate.pem(String(decoding: data, as: UTF8.self)), places: places, svg: svg, now: now, tools: tools)
        }
        return BIMI(record: record, from: from, gap: gap, logo: reading, evidence: judged)
    }

    /// Logos may come gzipped.
    private static func plain(_ data: Data, _ tools: Tools) -> Data? { data.starts(with: [0x1F, 0x8B]) ? tools.unzip(data) : data }

    private static func judge(_ file: [Data], places: [String], svg: Data?, now: Date, tools: Tools) async -> Evidence {
        let chain = file.compactMap(MarkCertificate.init)
        // An issuer's certificate is marked for logos too, but has none in it.
        guard let own = chain.first(where: { $0.logo != nil }) ?? chain.first else { return .failed(.invalid) }
        var faults: [Fault] = []
        // On a day it was valid, so that an expired one isn't called untrusted too.
        let trusted = tools.holds([own.der] + chain.map(\.der).filter { $0 != own.der }, min(max(now, own.starts), own.expires))
        // Only a certificate that holds gets to send the app to further addresses.
        let revocation = trusted ? await revocation(of: own, among: chain, now: now, tools: tools) : .unknown
        if revocation == .revoked { faults.append(.revoked) }
        if now > own.expires { faults.append(.expired) } else if now < own.starts { faults.append(.notYetValid) }
        if !trusted { faults.append(.untrusted) }
        if !own.isForMarks { faults.append(.notForMarks) }
        if !own.covers(places, selector: selector) { faults.append(.wrongDomain) }
        if let vouched = own.logo.flatMap({ plain($0, tools) }) {
            if BrandLogo(vouched).problems.contains(where: \.isFatal) { faults.append(.badLogo) }
            if let svg, svg != vouched { faults.append(.otherLogo) }
        } else {
            faults.append(.noLogo)
        }
        if !own.isLogged { faults.append(.unlogged) }
        return .read(own, faults, revocation)
    }

    /// Of the certificate and those above it, up to the root, which nobody can revoke.
    private static func revocation(of own: MarkCertificate, among chain: [MarkCertificate], now: Date, tools: Tools) async -> Revocation {
        let issuers = chain + MarkCertificate.roots.compactMap(MarkCertificate.init)
        var path: [(MarkCertificate, by: MarkCertificate)] = [], next = own
        while path.count < 4, next.subjectName != next.issuerName {
            guard let issuer = issuers.first(where: { $0.subjectName == next.issuerName }) else { return .unknown }
            path.append((next, issuer))
            next = issuer
        }
        return await withTaskGroup(of: Revocation.self) { group in
            for (certificate, issuer) in path { group.addTask { await revocation(certificate, by: issuer, now: now, tools: tools) } }
            var worst = Revocation.clear
            for await one in group where worst != .revoked && one != .clear { worst = one }
            return worst
        }
    }

    private static func revocation(_ certificate: MarkCertificate, by issuer: MarkCertificate, now: Date, tools: Tools) async -> Revocation {
        for address in certificate.revocationLists.prefix(2) {
            guard let data = await tools.revocationList(address), let list = RevocationList(data), list.issuerName == issuer.subjectName,
                  // The list comes over plain HTTP, so its signature is all that vouches for it.
                  tools.signed(issuer.der, list.signed), list.next.map({ $0 > now }) ?? true else { continue }
            return list.contains(certificate.serial) ? .revoked : .clear
        }
        return .unknown
    }

    /// Why inboxes that go by the standard won't show the logo; nil when they would, or could.
    public var blocker: String? {
        switch gap {
        case .missing: return "It needs a DMARC record that refuses failing mail"
        case .noAction: return "It needs DMARC to refuse failing mail or send it to spam"
        case .subdomains: return "DMARC takes no action for subdomains (sp=none)"
        case .partial: return "DMARC covers only part of the mail (pct)"
        case nil: break
        }
        switch evidence {
        case .read(_, let faults, _): if let first = faults.first { return first.explained(from) }
        case .failed(let why): return "The certificate \(why.explained)"
        case .none: break
        }
        switch logo {
        case .failed(let why): return "The logo \(why.explained)"
        case .read(let l): return l.problems.first(where: \.isFatal)?.explained
        }
    }
}

extension MTASTS.Failure {
    /// To follow what was fetched.
    public var explained: String {
        switch self {
        case .unreachable: "couldn't be fetched"
        case .badCertificate: "is on a server whose own certificate isn't trusted"
        case .status(let code): "couldn't be fetched: the server answered \(code)"
        case .invalid: "isn't a file of the right kind"
        }
    }
}

extension BIMI.Fault {
    public func explained(_ domain: String) -> String {
        switch self {
        case .revoked: "The certificate has been revoked"
        case .expired: "The certificate has expired"
        case .notYetValid: "The certificate isn't valid yet"
        case .untrusted: "The certificate isn't signed by a known issuer of logo certificates"
        case .notForMarks: "The certificate isn't one for logos"
        case .wrongDomain: "The certificate isn't for \(domain)"
        case .noLogo: "The certificate has no logo in it"
        case .badLogo: "The logo in the certificate isn't in the form inboxes accept"
        case .otherLogo: "The certificate is for a different logo"
        case .unlogged: "The certificate has no proof of being publicly logged"
        }
    }
}

extension BrandLogo.Problem {
    public var explained: String {
        switch self {
        case .notSVG: "The logo isn't an SVG picture"
        case .profile: "The logo isn't marked as SVG Tiny PS, the only form inboxes accept"
        case .noTitle: "The logo has no title, which the standard demands"
        case .forbidden(let names): "The logo uses \(names.joined(separator: ", ")), which the standard rules out"
        case .large(let size): "The logo is \(size / 1024) KB, and the standard advises at most \(BrandLogo.advisedSize / 1024)"
        }
    }
}
