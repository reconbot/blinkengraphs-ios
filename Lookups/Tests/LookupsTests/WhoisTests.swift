import Foundation
import Testing
@testable import Lookups

/// Replies in the layouts registries used in December 2026, with the names changed.
@Suite struct WhoisTests {
    private func found(_ reply: String, _ domain: String = "example.test") throws -> Registration {
        guard case .found(let r) = Whois.read(reply, for: domain) else { throw Unread() }
        return r
    }
    private struct Unread: Error {}
    private let day = Registration.date("2027-02-01")

    @Test func edu() throws {
        let r = try found("""
        This Registry database contains ONLY .EDU domains.\r
        A Web interface for the .EDU EDUCAUSE Whois Server is\r
        available at: http://whois.educause.edu\r
        -------------------------------------------------------------\r
        Domain Name: EXAMPLE.EDU\r
        \r
        Registrant:\r
        \tExample University\r
        \tCambridge, MA 02139\r
        \r
        Name Servers:\r
        \tNS2.EXAMPLE.NET\r
        \tNS1.EXAMPLE.NET\r
        \r
        Domain record activated:    23-May-1985\r
        Domain record last updated: 26-Dec-2026\r
        Domain expires:             01-Feb-2027\r
        """, "example.edu")
        #expect(r == Registration(registered: Registration.date("1985-05-23"), expires: day, nameServers: ["ns1.example.net", "ns2.example.net"], isWhois: true))
    }

    /// .io, .us, .co, .me and most others.
    @Test func icann() throws {
        let r = try found("""
        Domain Name: example.io
        Registrar WHOIS Server:
        Registrar URL:
        Creation Date: 2002-10-01T01:00:00Z
        Registry Expiry Date: 2027-02-01T01:00:00Z
        Registrar: Example Registrar, Inc.
        Domain Status: clientTransferProhibited https://icann.org/epp#clientTransferProhibited
        Domain Status: ok https://icann.org/epp#ok
        Registrant State/Province: CA
        Name Server: NS1.EXAMPLE.NET
        >>> Last update of WHOIS database: 2026-12-28T03:07:06Z <<<
        """)
        #expect(r == Registration(registrar: "Example Registrar, Inc.", registered: Registration.date("2002-10-01"), expires: day,
                                  nameServers: ["ns1.example.net"], status: ["client transfer prohibited", "ok"], isWhois: true,
                                  contacts: [Contact(roles: [.registrant], address: "CA")]))
    }

    /// A contact's or a registrar's own dates and status aren't the domain's.
    @Test func partiesKeepTheirOwnDates() throws {
        let italy = try found("""
        Domain:             example.it
        Status:             ok
        Expire Date:        2027-02-01

        Registrant
          Organization:     Example S.p.A.
          Created:          2018-03-02 19:04:02

        Registrar
          Organization:     Example Registrar
          Web:              https://www.example.com/

        Nameservers
          ns1.example.net
        """)
        #expect(italy == Registration(registrar: "Example Registrar", expires: day, nameServers: ["ns1.example.net"], status: ["ok"], isWhois: true))
        let austria = try found("""
        domain:            example.at
        registrar:         Example ( https://nic.at/registrar/1 )
        nserver:           ns1.example.net
        registered:        20001204 00:00:00

        organization:      Example LLC
        nic-hdl:           EX1-NICAT
        status:            linked
        created:           19990101
        """)
        #expect(austria == Registration(registrar: "Example", registered: Registration.date("2000-12-04"), nameServers: ["ns1.example.net"], isWhois: true))
    }

    /// Slovakia and Ukraine name the registrar by a handle, and spell it out in a block of its own.
    @Test func aHandleGivesWayToTheName() throws {
        let r = try found("Domain:       example.sk\nCreated:      2027-02-01\nAuthorised Registrar: EXAM-0001\n\nRegistrar:    EXAM-0001\nName:         Example Registrar\nOrganization: Example Holding\nCreated:      2018-06-27")
        #expect(r == Registration(registrar: "Example Registrar", registered: day, isWhois: true))
    }

    /// Russia's block for the domain has a `person` in it.
    @Test func aPersonAmongTheDomainsFieldsDoesNotEndThem() throws {
        let r = try found("domain:        EXAMPLE.RU\nperson:        Private Person\nregistrar:     EXAMPLE-RU\ncreated:       2027-02-01T21:00:00Z")
        #expect(r == Registration(registrar: "EXAMPLE-RU", registered: day, isWhois: true))
    }

    @Test func datesInSentences() throws {
        let r = try found("Domain Name: example.mo\nRecord created on 2027-02-01 22:59:12.55172\nRecord expires on 2027-02-01\n\nDomain name servers:\n--------------------\nns1.example.net")
        #expect(r == Registration(registered: day, expires: day, nameServers: ["ns1.example.net"], isWhois: true))
    }

    @Test func otherLayouts() throws {
        let japan = try found("[ JPRS database provides information on network administration. ]\n[Domain Name]    EXAMPLE.JP\np. [Name Server]    ns1.example.net\n[Expires on]     2027/02/01")
        #expect(japan == Registration(expires: day, nameServers: ["ns1.example.net"], isWhois: true))
        let guernsey = try found("Domain Status:\n     Active\n\nRegistrar:\n     Example Inc. (http://www.example.com)\n\nRelevant dates:\n     Registered on 1st February 2027 at 00:00:00.000\n\nName servers:\n     ns1.example.net")
        #expect(guernsey == Registration(registrar: "Example Inc.", registered: day, nameServers: ["ns1.example.net"], status: ["active"], isWhois: true))
        let denmark = try found("Domain:   example.dk\nDNS:      example.dk\nExpires:  2027-02-01\n\nNameservers\nHostname: ns1.example.net", "example.dk")
        #expect(denmark.nameServers == ["ns1.example.net"] && denmark.expires == day)
        let kazakhstan = try found("Registrant\nName...................: Example\nState..................: CA\n\nPrimary server.........: x\nExpiration date........: 2027-02-01 19:00:00 (GMT+0:00)")
        #expect(kazakhstan == Registration(expires: day, isWhois: true))
        #expect(try found("Domain: example.be\nStatus:\tNOT AVAILABLE\nRegistered:\tMon Feb 1 2027") == Registration(registered: day, isWhois: true))
    }

    @Test(arguments: ["2027-02-01T01:00:00Z", "2027. 02. 01.", "2027/02/01", "20270201 #162310", "01-02-2027", "01/02/2027 23:59:39", "1.2.2027", "01-Feb-2027",
                      "2027-Feb-01.", "February  1 2027", "Mon Feb 1 2027", "1st February 2027 at 00"])
    func dates(_ text: String) { #expect(Whois.date(text) == day) }

    @Test(arguments: ["", "never", "2027", "2027-13-01", "01-02-27", "99999999999", "N/A", "Feb 2027"])
    func notDates(_ text: String) { #expect(Whois.date(text) == nil) }

    @Test(arguments: ["Domain Name: x.edu\nThe domain name you requested was not found in our database.", "Domain: x.de\nStatus: free", "Domain:\tx.be\nStatus:\tAVAILABLE",
                      "No Data Found\n", "Domain Name: x.gs\nDomain Status: No Object Found", "% nothing found", "No matching record.", "No match!!", "The queried object does not exist: DOMAIN NOT FOUND"])
    func missing(_ reply: String) { #expect(Whois.read(reply, for: "x.test") == .missing) }

    @Test func aRefusalIsNotAnAbsence() {
        #expect(Whois.read("Requests of this client are not permitted. Please use https://www.nic.ch/whois/ for queries.", for: "example.ch") == .withheld)
        #expect(Whois.read("", for: "example.ch") == .withheld)
    }

    @Test func theRootNamesTheServer() {
        #expect(Whois.server("% IANA WHOIS server\n\ndomain:       EDU\n\nwhois:        whois.educause.edu\n") == .at("whois.educause.edu"))
        #expect(Whois.server("domain:       GR\n\nwhois:\n\nstatus:       ACTIVE\n") == .none)
        #expect(Whois.server("try later") == .unanswered)
    }

    @Test func aQueryIsOneName() {
        #expect(Whois.query("example.edu", at: "whois.educause.edu") == Array("example.edu\r\n".utf8))
        #expect(Whois.query("example.de", at: "whois.denic.de") == Array("-T dn example.de\r\n".utf8))
        #expect(Whois.query("example.edu\r\nother.edu", at: "whois.educause.edu") == nil)
    }

    @Test func aLongReplyIsBounded() throws {
        let r = try found("Registrar: \(String(repeating: "x", count: 5000))\n" + (0..<3000).map { "Name Server: ns\($0).example.net\nStatus: s\($0) x\n" }.joined())
        #expect(r.nameServers.count == mostServers && r.status.count == 20 && r.registrar?.unicodeScalars.count == 101)
    }
}
