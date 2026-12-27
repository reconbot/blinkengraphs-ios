import Foundation
import Testing
@testable import Lookups

/// The files `scripts/bimi-fixtures.py` makes, on 1 June 2026.
private func file(_ name: String) -> Data { try! Data(contentsOf: Bundle.module.url(forResource: "BIMI/\(name)", withExtension: nil)!) }
private let june = Date(timeIntervalSince1970: 1_780_272_000)
private let address = "https://logo.example.com/"

private func tools(logo: BIMI.Tools.File? = nil, certificate: String = "good.pem", lists: [String]? = nil, holds: Bool = true, signed: Bool = true) -> BIMI.Tools {
    BIMI.Tools(
        fetch: { url in url.hasSuffix(".svg") ? logo ?? .data(file("logo.svg")) : url.hasSuffix(".pem") ? .data(file(certificate)) : .failed(.unreachable) },
        revocationList: { url in
            let name = url.replacing("http://crl.example/", with: "")
            return lists?.contains(name) ?? true ? file(name) : nil
        },
        unzip: { $0 == file("logo.svgz") ? file("logo.svg") : nil },
        holds: { chain, _ in holds && chain.count == 3 }, signed: { _, _ in signed })
}

private let record = "v=BIMI1; l=\(address)a.svg; a=\(address)a.pem"

private func read(_ records: [String: [String]] = ["default._bimi.example.com": [record]], domain: String = "example.com",
                  dmarc: String? = "v=DMARC1; p=reject", tools: BIMI.Tools = tools()) async -> BIMI.Reading {
    let ask: Ask = { name, type in
        let texts = name == "_dmarc.example.com" ? dmarc.map { [$0] } ?? [] : records[name] ?? []
        return type != .txt || texts.isEmpty ? .none : .records(texts.map { Record(name: name, type: .txt, ttl: 60, value: .text($0)) })
    }
    return await BIMI.read(domain, dmarc: DMARC.read(domain, ask: ask), now: june, ask: ask, tools: tools)
}

private func found(_ reading: BIMI.Reading) throws -> BIMI {
    guard case .found(let b) = reading else { throw URLError(.badServerResponse) }
    return b
}

private func evidence(_ tools: BIMI.Tools) async throws -> (certificate: MarkCertificate, faults: [BIMI.Fault], revocation: BIMI.Revocation) {
    guard case .read(let c, let f, let r) = try found(await read(tools: tools)).evidence else { throw URLError(.badServerResponse) }
    return (c, f, r)
}

@Suite struct BIMIRecordTests {
    @Test func recordsThatNameNoLogo() async {
        func one(_ text: String...) async -> BIMI.Reading { await read(["default._bimi.example.com": text]) }
        #expect(await read([:]) == .none)
        // A wildcard TXT record answers for this name too.
        #expect(await one("v=spf1 -all") == .none)
        #expect(await one("v=BIMI1; l=; a=;") == .declined(record: "v=BIMI1; l=; a=;", perSender: false))
        #expect(await one("v=BIMI1; l=; a=; lps=wallet") == .declined(record: "v=BIMI1; l=; a=; lps=wallet", perSender: true))
        #expect(await one(record, record) == .several(at: "example.com"))
        for bad in ["v=BIMI1", "v=BIMI1; l=http://example.com/a.svg", "v=BIMI1; l=a.svg", "v=BIMI1; l=; a=\(address)a.pem", "v=BIMI1; l=\(address)a.svg; a=x"] {
            #expect(await one(bad) == .badRecord(bad))
        }
    }

    @Test func aSubdomainUsesTheRecordAbove() async throws {
        let b = try found(await read(domain: "mail.example.com"))
        #expect(b.from == "example.com" && b.blocker == nil)
    }

    @Test func dmarcMustBeEnforced() async throws {
        func gap(_ dmarc: String?) async throws -> BIMI.Gap? { try found(await read(dmarc: dmarc)).gap }
        #expect(try await gap("v=DMARC1; p=reject") == nil)
        #expect(try await gap("v=DMARC1; p=quarantine; pct=100") == nil)
        #expect(try await gap("v=DMARC1; p=quarantine; pct=50") == .partial)
        #expect(try await gap("v=DMARC1; p=reject; sp=none") == .subdomains)
        #expect(try await gap("v=DMARC1; p=none") == .noAction)
        #expect(try await gap(nil) == .missing)
    }

    @Test func aLogoWithoutACertificateIsNoFault() async throws {
        let b = try found(await read(["default._bimi.example.com": ["v=BIMI1;l=\(address)a.svg"]]))
        #expect(b.evidence == .none && b.blocker == nil)
    }
}

@Suite struct MarkCertificateTests {
    @Test func aGoodOneIsRead() async throws {
        let (c, faults, revocation) = try await evidence(tools())
        #expect(faults.isEmpty && revocation == .clear)
        #expect(c.kind == .verified && c.mark == "Registered Mark" && c.organization == "Example, Inc." && c.issuer == "Example Trust")
        #expect(c.names == ["example.com"] && c.logo == file("logo.svgz"))
        #expect(c.expires == Date(timeIntervalSince1970: 1_798_761_600))
    }

    @Test func aNameMayCarryTheSelector() async throws {
        let (c, faults, _) = try await evidence(tools(certificate: "common.pem"))
        #expect(c.kind == .common && faults.isEmpty)
    }

    @Test func faults() async throws {
        #expect(try await evidence(tools(certificate: "expired.pem")).faults == [.expired])
        #expect(try await evidence(tools(certificate: "elsewhere.pem")).faults == [.wrongDomain])
        #expect(try await evidence(tools(certificate: "web.pem")).faults == [.notForMarks, .noLogo, .unlogged])
        #expect(try await evidence(tools(logo: .data(file("logo.svg") + Data("\n".utf8)))).faults == [.otherLogo])
        #expect(try await evidence(tools(logo: .data(file("logo.svgz")))).faults.isEmpty)
    }

    @Test func revocation() async throws {
        let taken = try await evidence(tools(certificate: "revoked.pem"))
        #expect(taken.faults == [.revoked] && taken.revocation == .revoked)
        // Revoked stands even where the issuer's own standing can't be told.
        #expect(try await evidence(tools(certificate: "revoked.pem", lists: ["issuer.crl"])).revocation == .revoked)
        #expect(try await evidence(tools(lists: ["issuer.crl"])).revocation == .unknown)
        // A list anyone on the way could have written says nothing.
        #expect(try await evidence(tools(certificate: "revoked.pem", signed: false)).revocation == .unknown)
    }

    @Test func anUntrustedOneSendsTheAppNowhere() async throws {
        let (_, faults, revocation) = try await evidence(tools(certificate: "revoked.pem", holds: false))
        #expect(faults == [.untrusted] && revocation == .unknown)
    }

    @Test func rootsAreAllThere() {
        let roots = MarkCertificate.roots.compactMap(MarkCertificate.init)
        #expect(Set(roots.compactMap(\.issuer)) == ["DigiCert, Inc.", "GlobalSign nv-sa", "SSL Corporation", "GoDaddy.com", "Entrust, Inc."])
        #expect(roots.count == 6 && roots.allSatisfy { $0.subjectName == $0.issuerName })
    }

    @Test func brokenEncodingIsRefusedNotRead() {
        let der = MarkCertificate.pem(String(decoding: file("good.pem"), as: UTF8.self))[0]
        for n in 0..<der.count { #expect(MarkCertificate(der.prefix(n)) == nil) }
        // Whatever a flipped byte makes of it, reading ends.
        for i in der.indices { var bad = der; bad[i] ^= 0xFF; _ = MarkCertificate(bad) }
        let list = file("issuer.crl")
        for n in 0..<list.count { #expect(RevocationList(list.prefix(n)) == nil) }
        for i in list.indices { var bad = list; bad[i] ^= 0xFF; _ = RevocationList(bad) }
    }
}

@Suite struct BrandLogoTests {
    private func problems(_ svg: String) -> [BrandLogo.Problem] { BrandLogo(Data(svg.utf8)).problems }

    @Test func theProfile() {
        #expect(BrandLogo(file("logo.svg")).problems.isEmpty)
        #expect(BrandLogo(file("logo.svg")).svg == file("logo.svg"))
        #expect(BrandLogo(Data("<html></html>".utf8)).svg == nil)
        let head = #"<svg xmlns="http://www.w3.org/2000/svg" version="1.2" baseProfile="tiny-ps">"#
        #expect(problems("<svg xmlns=\"http://www.w3.org/2000/svg\"><title>A</title></svg>") == [.profile])
        #expect(problems("\(head)<g><title>A</title></g></svg>") == [.noTitle])
        #expect(problems("\(head)<title>A</title><script/><g><image/></g></svg>") == [.forbidden(["image", "script"])])
        #expect(problems("\(head)<title>A</title><desc>\(String(repeating: "a", count: 40_000))</desc></svg>") == [.large(40_111)])
        #expect(problems("<html><body/></html>") == [.notSVG])
        #expect(problems("\(head)<title>A") == [.notSVG])
        #expect(problems("") == [.notSVG])
    }
}
