import Foundation
import Testing
@testable import Lookups

private func service(_ port: UInt16, _ reply: String) -> Service { service(port, Array(reply.utf8)) }
private func service(_ port: UInt16, _ reply: [UInt8]) -> Service {
    Service(ServicePort.list(typed: Int(port)).first { $0.port == port }!, reply: reply)
}

@Suite struct RecogTests {
    private struct Example: Decodable { let index: Int; let text: String; let expected: [String: String] }

    /// Recog's own examples, through this platform's regular expressions.
    @Test(arguments: Recog.Family.allCases) func namesItsOwnExamples(_ family: Recog.Family) throws {
        let url = try #require(Bundle.module.url(forResource: "recog-examples", withExtension: "json"))
        let all = try JSONDecoder().decode([String: [Example]].self, from: Data(contentsOf: url))
        let examples = try #require(all[family.rawValue])
        #expect(!examples.isEmpty)
        for e in examples {
            let m = Recog.shared.match(family, e.text)
            #expect(m != nil, "\(family) \(e.index): \(e.text)")
            // An earlier, broader pattern may take an example; its values count only from its own.
            guard let m, m.index == e.index else { continue }
            for (name, value) in e.expected { #expect(m.values[name] == value, "\(family) \(e.index) \(name): \(e.text)") }
        }
    }

    /// A stranger picks the text, so none may hold a pattern up.
    @Test(arguments: Recog.Family.allCases) func hostileTextEndsSoon(_ family: Recog.Family) {
        let start = ContinuousClock.now
        for piece in ["a", " ", "1.", "foo.bar SMTP NAVIEG 2.0.1; ", "x-", "(", "\r\n", "a b ", "Server "] {
            _ = Recog.shared.match(family, String(repeating: piece, count: 1100))
        }
        #expect(ContinuousClock.now - start < .seconds(15))
    }
}

@Suite struct ServiceTests {
    @Test func namesSSH() {
        let s = service(22, "SSH-2.0-OpenSSH_9.6p1 Ubuntu-3ubuntu13.5\r\n")
        #expect(s.name == "OpenSSH 9.6p1" && s.details.first == "SSH" && s.details.contains { $0.hasPrefix("On Ubuntu Linux") })
        #expect(service(22, "SSH-2.0-Something_1\r\n").details == ["It says “Something_1”"])
    }

    /// What is said decides, not the port.
    @Test func trustsTheReplyOverThePort() {
        #expect(service(443, "SSH-2.0-OpenSSH_9.6\r\n").details.first == "SSH, over TLS")
        #expect(service(8443, "HTTP/1.0 200 ok\r\n\r\n").details == ["Over TLS"])
        #expect(service(2222, "SSH-2.0-dropbear_2022.83\r\n").identified)
    }

    @Test func namesWebServers() {
        let s = service(80, "HTTP/1.1 200 OK\r\nserver: nginx/1.24.0 (Ubuntu)\r\n\r\n<html><head><TITLE lang=en>Welcome &amp; hello</TITLE>")
        #expect(s.name == "nginx 1.24.0")
        #expect(s.details == ["Web server", "On Ubuntu", "Page title “Welcome & hello”"])
        let app = service(8006, "HTTP/1.1 200 OK\r\nServer: Caddy\r\n\r\n<title>pve - Proxmox Virtual Environment</title>")
        #expect(app.name == "Proxmox Virtual Environment" && app.details.contains("Served by Caddy"))
        let own = service(80, "HTTP/1.1 200 OK\r\nServer: nginx/1.24.0\r\n\r\n<title>Welcome to nginx!</title>")
        #expect(own.name == "nginx 1.24.0" && own.details == ["Web server", "Page title “Welcome to nginx!”"])
        let moved = service(80, "HTTP/1.1 301 Moved Permanently\r\nLocation: https://example.com/a?b=c\r\n\r\n")
        #expect(moved.name == "Web server" && moved.details == ["Sends visitors to https://example.com"])
    }

    @Test func knowsAServerThatWantsTLS() {
        #expect(Service.wantsTLS([0x15, 3, 1, 0, 2, 2, 70]))
        #expect(Service.wantsTLS(Array("HTTP/1.1 400 Bad Request\r\n\r\nThe plain HTTP request was sent to HTTPS port".utf8)))
        #expect(!Service.wantsTLS(Array("HTTP/1.1 200 OK\r\n\r\nUse HTTPS".utf8)))
    }

    @Test func tellsMailFromFTP() {
        #expect(service(21, "220 (vsFTPd 3.0.5)\r\n").name == "vsFTPd 3.0.5")
        #expect(service(25, "220 mx.example.com ESMTP Postfix (Ubuntu)\r\n").name == "Postfix")
        #expect(service(25, "554 mx.example.com\r\n").details.contains("It turns this network away"))
        #expect(service(21, "220-Hello\r\n220 there\r\n").name == "FTP")
        #expect(!service(9090, "220 there\r\n").identified)
        #expect(service(143, "* OK [CAPABILITY IMAP4rev1] Dovecot (Ubuntu) ready.\r\n").name == "Dovecot")
        #expect(service(110, "+OK Dovecot ready.\r\n").name == "Dovecot")
    }

    @Test func readsDatabases() {
        let greeting: [UInt8] = [10] + Array("8.0.36-0ubuntu0.22.04.1".utf8) + [0, 1, 2, 3, 4]
        #expect(service(3306, [UInt8(greeting.count), 0, 0, 0] + greeting).name.hasPrefix("MySQL 8.0.36"))
        #expect(service(5432, "S").details == ["Offers TLS"])
        #expect(service(6379, "-NOAUTH Authentication required.\r\n").warning == nil)
        #expect(service(6379, "+PONG\r\n").warning != nil)
        let sql: [UInt8] = [4, 1, 0, 0x2B, 0, 0, 1, 0, 0, 0, 0x1A, 0, 6, 1, 0, 0x20, 0, 1, 2, 0, 0x21, 0, 1, 3, 0, 0x22, 0, 0, 4, 0, 0x22, 0, 1, 0xFF,
                            16, 0, 0x10, 0x19, 0, 0, 2, 0, 0]
        #expect(service(1433, sql).name == "SQL Server 2022" && service(1433, sql).details == ["Database", "Version 16.0.4121"])
        for n in 0..<sql.count { _ = service(1433, Array(sql.prefix(n))) }
    }

    @Test func warnsOfOpenDoors() {
        #expect(service(1883, [0x20, 2, 0, 0]).warning != nil)
        #expect(service(1883, [0x20, 2, 0, 5]).details == ["Asks for a password"])
        let telnet = service(23, [0xFF, 0xFD, 24, 0xFF, 0xFB, 1] + Array("\r\nrouter login: ".utf8))
        #expect(telnet.details.contains("It says “router login:”") && telnet.warning != nil)
    }

    @Test func saysWhenItCannotTell() {
        #expect(service(27017, "").details == ["This port is usually MongoDB."])
        #expect(service(8080, "").details == ["It didn't say what it is.", "This port is usually a web app."])
        #expect(service(2222, "hi\u{1B}[31m").details.count == 1)
        #expect(!service(6379, [0, 159, 1]).identified)
    }

    @Test func noReplyCrashesIt() {
        var random = SystemRandomNumberGenerator()
        let starts: [[UInt8]] = [[], [0xFF, 0xFD], [0x30, 0x84], [4], [0x20, 2], Array("220".utf8), Array("HTTP/".utf8), Array("* OK".utf8), [0, 40]]
        for port in ServicePort.common {
            for start in starts {
                for n in [0, 1, 4, 12, 90] { _ = Service(port, reply: start + (0..<n).map { _ in UInt8.random(in: 0...255, using: &random) }) }
            }
        }
    }

    @Test func listsATypedPortOnce() {
        #expect(ServicePort.list(typed: 443) == ServicePort.common && ServicePort.list(typed: nil) == ServicePort.common)
        #expect(ServicePort.list(typed: 2222).map(\.port).contains(2222))
        #expect(Set(ServicePort.common.map(\.port)).count == ServicePort.common.count)
        let web = ServicePort.common.first { $0.port == 443 }!
        #expect(String(decoding: web.opening(host: "2001:db8::1")!, as: UTF8.self).contains("Host: [2001:db8::1]\r\n"))
    }
}

@Suite struct ServiceSweepTests {
    private func sweep(_ readings: [PortReading]) -> ServiceSweep {
        var s = ServiceSweep(total: readings.count)
        for (i, r) in readings.enumerated() { s.set(UInt16(i + 1), r) }
        return s
    }
    private let mute = PortReading.open(service(8080, ""))
    private let ssh = PortReading.open(service(22, "SSH-2.0-OpenSSH_9.6\r\n"))

    @Test func headlines() {
        #expect(ServiceSweep(total: 2).headline("h") == nil)
        #expect(sweep([.closed, .silent]).headline("h")?.title == "No services found")
        #expect(sweep([.silent, .silent]).headline("h")?.title == "Nothing answered")
        #expect(sweep([.denied, .denied]).headline("h")?.title == "Local Network is off")
        #expect(sweep([ssh, .closed]).headline("h")?.title == "1 service found")
        #expect(sweep([.open(service(6379, "+PONG\r\n")), .closed]).headline("h")?.level == .warn)
    }

    @Test func doesNotBelieveAHostWithEverythingOpen() {
        #expect(sweep([mute, mute, mute, mute, ssh]).isIntercepted)
        #expect(!sweep([ssh, ssh, ssh, mute, mute]).isIntercepted)
        #expect(!sweep([mute, .closed, .closed]).isIntercepted)
    }
}
