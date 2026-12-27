import Foundation
import Testing
@testable import Lookups

@Suite struct InternetProviderTests {
    @Test func aBrandWinsOverTheRegisteredName() {
        #expect(InternetProvider.known("701") == "Verizon")
        #expect(InternetProvider.known("AS7018") == "AT&T")
        #expect(InternetProvider.known("6128") == "Optimum")
        #expect(InternetProvider.known("64500") == nil && InternetProvider.known("") == nil)
    }

    @Test func theRegisteredNameLosesItsCompanyForm() {
        #expect(InternetProvider.plain("Cox Communications, LLC") == "Cox Communications")
        #expect(InternetProvider.plain("T-Mobile USA, Inc.") == "T-Mobile USA")
        #expect(InternetProvider.plain("Telefonica Germany GmbH & Co.OHG") == "Telefonica Germany GmbH & Co.OHG")
        #expect(InternetProvider.plain("Orange S.A.") == "Orange")
        #expect(InternetProvider.plain("SingTel Optus Pty Ltd") == "SingTel Optus")
        #expect(InternetProvider.plain("Limited") == "Limited")
    }

    @Test func readsTheOrganizationNotTheMaintainer() {
        func answer(_ kind: String) -> Data {
            Data(#"""
            {"objectClassName":"\#(kind)","name":"EXAMPLE-AS","entities":[
             {"roles":["registrant"],"vcardArray":["vcard",[["fn",{},"text","EXAMPLE-MNT"],["kind",{},"text","individual"]]]},
             {"roles":["registrant"],"vcardArray":["vcard",[["fn",{},"text","Example Fiber, Inc."],["kind",{},"text","org"]]]}]}
            """#.utf8)
        }
        #expect(InternetProvider.name(rdap: answer("autnum")) == "Example Fiber")
        #expect(InternetProvider.name(rdap: answer("ip network")) == nil)
        #expect(InternetProvider.name(rdap: Data(#"{"objectClassName":"autnum","name":"EXAMPLE-AS"}"#.utf8)) == nil)
    }

    @Test func findsTheRegistryOfANumber() throws {
        let list = try #require(RDAPNumbers(Data(#"{"services":[[["1-1876","2043"],["https://a.test/registry/"]],[["64496-64511"],["https://b.test/"]]]}"#.utf8)))
        #expect(list.url(for: "701")?.absoluteString == "https://a.test/registry/autnum/701")
        #expect(list.url(for: "AS2043")?.absoluteString == "https://a.test/registry/autnum/2043")
        #expect(list.url(for: "64500")?.absoluteString == "https://b.test/autnum/64500")
        #expect(list.url(for: "2044") == nil && list.url(for: "x") == nil)
    }
}
