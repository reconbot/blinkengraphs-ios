import Foundation

/// A port worth trying on any host, and how to get what listens there to say what it is (ADR 0041).
public struct ServicePort: Hashable, Sendable {
    /// What the app does once connected.
    public enum Hello: Hashable, Sendable {
        /// Waits: the server speaks first.
        case listen
        /// Asks for the front page.
        case web
        /// Sends these bytes, the protocol's own opening.
        case send([UInt8])
        /// Sends nothing. A printer prints what it is sent.
        case nothing
    }

    public let port: UInt16
    /// What this port is for, by registration or by habit.
    public let usual: String
    public let hello: Hello
    public let tls: Bool

    init(_ port: UInt16, _ usual: String, _ hello: Hello, tls: Bool = false) {
        self.port = port; self.usual = usual; self.hello = hello; self.tls = tls
    }

    /// The same port, spoken to over TLS.
    public var overTLS: ServicePort { ServicePort(port, usual, hello, tls: true) }

    /// Registered ports (https://www.iana.org/assignments/service-names-port-numbers) that people run
    /// servers on, and the ones home and office software uses by default. Not a port scan.
    public static let common: [ServicePort] = [
        ServicePort(21, "FTP", .listen),
        ServicePort(22, "SSH", .listen),
        ServicePort(23, "Telnet", .listen),
        ServicePort(25, "mail (SMTP)", .listen),
        ServicePort(53, "DNS", .send(Opening.dnsVersion)),
        ServicePort(80, "web", .web),
        ServicePort(110, "mail (POP3)", .listen),
        ServicePort(143, "mail (IMAP)", .listen),
        ServicePort(389, "LDAP", .send(Opening.ldap)),
        ServicePort(443, "web", .web, tls: true),
        ServicePort(445, "Windows file sharing (SMB)", .send(Opening.smb)),
        ServicePort(465, "mail (SMTP)", .listen, tls: true),
        ServicePort(554, "camera video (RTSP)", .send(Opening.rtsp)),
        ServicePort(587, "mail (SMTP)", .listen),
        ServicePort(631, "printing (IPP)", .web),
        ServicePort(636, "LDAP", .send(Opening.ldap), tls: true),
        ServicePort(993, "mail (IMAP)", .listen, tls: true),
        ServicePort(995, "mail (POP3)", .listen, tls: true),
        ServicePort(1433, "SQL Server", .send(Opening.sqlServer)),
        ServicePort(1883, "MQTT", .send(Opening.mqtt)),
        ServicePort(3000, "a web app", .web),
        ServicePort(3306, "MySQL", .listen),
        ServicePort(3389, "Remote Desktop", .send(Opening.remoteDesktop)),
        ServicePort(5000, "a web app", .web),
        ServicePort(5001, "a web app", .web, tls: true),
        ServicePort(5432, "PostgreSQL", .send(Opening.postgres)),
        ServicePort(5900, "screen sharing (VNC)", .listen),
        ServicePort(5985, "Windows Remote Management", .web),
        ServicePort(6379, "Redis", .send(Opening.redis)),
        ServicePort(7125, "Moonraker, for 3D printers", .web),
        ServicePort(8000, "a web app", .web),
        ServicePort(8006, "Proxmox", .web, tls: true),
        ServicePort(8080, "a web app", .web),
        ServicePort(8123, "Home Assistant", .web),
        ServicePort(8443, "a web app", .web, tls: true),
        ServicePort(8883, "MQTT", .send(Opening.mqtt), tls: true),
        ServicePort(9090, "a web app", .web),
        ServicePort(9100, "a printer", .nothing),
        ServicePort(27017, "MongoDB", .nothing),
        ServicePort(32400, "Plex", .web),
    ]

    /// The common ports, and the one the person typed. That one is asked for a web page: a server
    /// that speaks first says what it is anyway.
    public static func list(typed: Int?) -> [ServicePort] {
        guard let typed = typed.flatMap(UInt16.init(exactly:)), !common.contains(where: { $0.port == typed }) else { return common }
        return (common + [ServicePort(typed, "", .web)]).sorted { $0.port < $1.port }
    }

    /// What to send to `host`; nil to send nothing.
    public func opening(host: String) -> [UInt8]? {
        switch hello {
        case .listen, .nothing: return nil
        case .send(let bytes): return bytes
        case .web:
            let name = host.contains(":") ? "[\(host)]" : host
            let at = port == (tls ? 443 : 80) ? name : "\(name):\(port)"
            return Array("GET / HTTP/1.1\r\nHost: \(at)\r\nUser-Agent: blinkengraphs\r\nAccept: */*\r\nConnection: close\r\n\r\n".utf8)
        }
    }
}

/// Each protocol's own first message. None signs in with a name or changes anything.
enum Opening {
    static let dnsID: UInt16 = 0x626C

    /// `version.bind TXT` in class CHAOS, over TCP: any reply shows it is DNS (RFC 4892).
    static let dnsVersion: [UInt8] = {
        var query = DNSReply.query(id: dnsID, name: "version.bind", type: .txt) ?? []
        query[query.count - 1] = 3
        return [0, UInt8(query.count)] + query
    }()

    /// A search of the root entry, which servers answer before anyone signs in (RFC 4512 section 5.1).
    static let ldap: [UInt8] = {
        func tlv(_ tag: UInt8, _ body: [UInt8]) -> [UInt8] { [tag, UInt8(body.count)] + body }
        let attributes = ["supportedCapabilities", "vendorName", "vendorVersion"].flatMap { tlv(0x04, Array($0.utf8)) }
        let search = tlv(0x04, []) + tlv(0x0A, [0]) + tlv(0x0A, [0]) + tlv(0x02, [0]) + tlv(0x02, [0]) + tlv(0x01, [0])
            + tlv(0x87, Array("objectClass".utf8)) + tlv(0x30, attributes)
        return tlv(0x30, tlv(0x02, [1]) + tlv(0x63, search))
    }()

    /// SMB2 NEGOTIATE offering 2.0.2 to 3.0.2 (MS-SMB2 section 2.2.3).
    static let smb: [UInt8] = {
        let header: [UInt8] = [0xFE, 0x53, 0x4D, 0x42, 64, 0] + [UInt8](repeating: 0, count: 8) + [1, 0] + [UInt8](repeating: 0, count: 48)
        let dialects: [UInt8] = [0x02, 0x02, 0x10, 0x02, 0x00, 0x03, 0x02, 0x03]
        let body: [UInt8] = [36, 0, 4, 0, 1, 0, 0, 0, 0, 0, 0, 0] + Array("blinkengraphs   ".utf8) + [UInt8](repeating: 0, count: 8) + dialects
        return [0, 0, 0, UInt8(header.count + body.count)] + header + body
    }()

    static let rtsp = Array("OPTIONS * RTSP/1.0\r\nCSeq: 1\r\nUser-Agent: blinkengraphs\r\n\r\n".utf8)

    /// TDS PRELOGIN with a version and "no encryption here" (MS-TDS section 2.2.6.5).
    static let sqlServer: [UInt8] = [0x12, 1, 0, 26, 0, 0, 0, 0, 0, 0, 11, 0, 6, 1, 0, 17, 0, 1, 0xFF, 0, 0, 0, 0, 0, 0, 2]

    /// CONNECT, version 3.1.1, with no name, password or client ID (MQTT section 3.1).
    static let mqtt: [UInt8] = [0x10, 12, 0, 4] + Array("MQTT".utf8) + [4, 2, 0, 10, 0, 0]

    /// X.224 connection request offering TLS and CredSSP (MS-RDPBCGR section 2.2.1.1).
    static let remoteDesktop: [UInt8] = [3, 0, 0, 19, 14, 0xE0, 0, 0, 0, 0, 0, 1, 0, 8, 0, 3, 0, 0, 0]

    /// SSLRequest, answered with one letter: https://www.postgresql.org/docs/current/protocol-message-formats.html
    static let postgres: [UInt8] = [0, 0, 0, 8, 4, 0xD2, 0x16, 0x2F]

    static let redis = Array("PING\r\n".utf8)
}
