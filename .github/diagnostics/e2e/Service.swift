import Foundation

/// What answers on an open port, as far as it says (ADR 0041).
public struct Service: Equatable, Sendable {
    public let port: UInt16
    /// The software where it is known, else the kind of service, else "Open".
    public let name: String
    /// The kind of service, what it runs on, and anything else it said, a line each.
    public let details: [String]
    /// Something the owner may not want.
    public let warning: String?
    /// It said enough to tell what kind of service it is.
    public let identified: Bool

    /// What it is, from the first thing it sent. The bytes decide, not the port: SSH on 443 is SSH.
    public init(_ port: ServicePort, reply: [UInt8]) {
        self.port = port.port
        guard let found = Finding(reply, port) else {
            name = "Open"
            // Bytes that aren't text would read as noise.
            let line = reply.allSatisfy { $0 == 9 || $0 == 10 || $0 == 13 || $0 >= 32 } ? tidy(String(decoding: reply, as: UTF8.self)) : ""
            details = [
                line.isEmpty ? (port.hello == .nothing ? nil : "It didn't say what it is.") : "It says “\(line)”",
                port.usual.isEmpty ? nil : "This port is usually \(port.usual).",
            ].compactMap { $0 }
            warning = nil
            identified = false
            return
        }
        name = found.name ?? found.kind
        let kind = found.name == nil ? (port.tls ? ["Over TLS"] : []) : [found.kind + (port.tls ? ", over TLS" : "")]
        details = kind + found.details
        warning = found.warning
        identified = true
    }

    /// A web server that was asked in the clear and wants TLS: a TLS alert, or a page saying so.
    public static func wantsTLS(_ reply: [UInt8]) -> Bool {
        if reply.count >= 3, reply[0] == 0x15 || reply[0] == 0x16, reply[1] == 3 { return true }
        let text = String(decoding: reply.prefix(2048), as: UTF8.self)
        return text.hasPrefix("HTTP/") && text.contains("HTTPS") && HTTPHead(text)?.status == 400
    }
}

/// One line a person can read, from text a stranger sent.
private func tidy(_ text: String) -> String {
    let line = String(text.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : Character($0) })
        .split(separator: " ").joined(separator: " ")
    return line.count > 100 ? line.prefix(100) + "…" : line
}

private struct Finding {
    let kind: String
    var name: String?
    var details: [String] = []
    var warning: String?

    init(_ kind: String, name: String? = nil, details: [String] = [], warning: String? = nil) {
        self.kind = kind; self.name = name; self.details = details; self.warning = warning
    }

    init?(_ bytes: [UInt8], _ port: ServicePort) {
        guard !bytes.isEmpty else { return nil }
        let text = String(decoding: bytes, as: UTF8.self)
        guard let found = Self.spoken(text, port) ?? Self.packet(bytes) ?? Self.answer(bytes, text, to: port) else { return nil }
        self = found
    }

    /// Protocols of text, each known by how its first line begins.
    private static func spoken(_ text: String, _ port: ServicePort) -> Finding? {
        // "\r\n" is one Character, so lines are split on either form.
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard let first = lines.first else { return nil }
        if first.hasPrefix("SSH-") {
            let software = first.split(separator: "-", maxSplits: 2).last.map(String.init) ?? ""
            return greeting("SSH", .ssh, [software], said: software)
        }
        if first.hasPrefix("HTTP/") { return web(text) }
        if first.hasPrefix("RTSP/") {
            let server = HTTPHead(text)?.fields["server"]
            return greeting("Camera or video stream (RTSP)", .rtsp, [server].compactMap { $0 }, said: server)
        }
        if first.hasPrefix("RFB ") {
            // Apple's own version number, which Screen Sharing on a Mac sends.
            return first.hasPrefix("RFB 003.889") ? Finding("Screen sharing (VNC)", name: "macOS Screen Sharing") : Finding("Screen sharing (VNC)")
        }
        if first.hasPrefix("* OK") || first.hasPrefix("* PREAUTH") || first.hasPrefix("* BYE") {
            return greeting("Mail (IMAP)", .imap, [after(first, words: 2)], said: after(first, words: 2))
        }
        if first.hasPrefix("+OK") { return greeting("Mail (POP3)", .pop, [after(first, words: 1)], said: after(first, words: 1)) }

        let code = first.prefix(3)
        guard code.count == 3, ["220", "421", "554", "530"].contains(code), first.count == 3 || " -".contains(first.dropFirst(3).first!) else { return nil }
        let said = lines.filter { $0.hasPrefix(code) }.map { String($0.dropFirst(4)) }
        // FTP and SMTP greet alike, so the words decide and then the port.
        let all = said.joined(separator: " ").lowercased()
        let mail = all.contains("smtp") || !all.contains("ftp") && port.usual.contains("SMTP")
        guard mail || all.contains("ftp") || port.usual == "FTP" else { return nil }
        // A greeting of several lines is matched whole, then line by line.
        var found = greeting(mail ? "Mail (SMTP)" : "FTP", mail ? .smtp : .ftp, (said.count > 1 ? [said.joined(separator: "\r\n")] : []) + said, said: said.first)
        if code != "220" { found.details.append("It turns this network away") }
        return found
    }

    private static func after(_ line: String, words: Int) -> String {
        line.split(separator: " ", maxSplits: words, omittingEmptySubsequences: false).dropFirst(words).first.map(String.init) ?? ""
    }

    private static func greeting(_ kind: String, _ family: Recog.Family, _ texts: [String], said: String?) -> Finding {
        let match = texts.lazy.compactMap { Recog.shared.match(family, $0) }.first
        let said = tidy(said ?? "")
        var details = [match?.system.map { "On \($0)" }, match?.software == nil ? nil : match?.device].compactMap { $0 }
        let name = match?.software ?? match?.device
        // Its own words, where nothing recognized them.
        if name == nil, !said.isEmpty { details.append("It says “\(said)”") }
        return Finding(kind, name: name, details: details)
    }

    private static func web(_ text: String) -> Finding? {
        guard let head = HTTPHead(text) else { return nil }
        let server = head.fields["server"], title = head.title
        let program = server.flatMap { Recog.shared.match(.http, $0) }
        // The page and its sign-in name the application, which the Server header seldom does.
        let app = [title.flatMap { Recog.shared.match(.title, $0) }, head.fields["www-authenticate"].flatMap { Recog.shared.match(.realm, $0) }]
            .lazy.compactMap { $0 }.first { $0.software != nil || $0.device != nil }
        let running = program?.software ?? program?.device ?? server.map(tidy).flatMap { $0.isEmpty ? nil : $0 }
        let page = app?.software ?? app?.device
        // nginx's own front page names nginx, without the version its header gives.
        let name = page.flatMap { running?.hasPrefix($0) == true ? nil : $0 } ?? running
        var details: [String] = []
        if let running, running != name { details.append("Served by \(running)") }
        // "nginx/1.24.0 (Ubuntu)": the comment is where a server puts its system.
        let comment = server?.split(separator: "(").dropFirst().first?.split(separator: ")").first.map(String.init)
        if let system = program?.system ?? app?.system ?? comment.flatMap({ $0.allSatisfy(\.isLetter) ? $0 : nil }), system != name { details.append("On \(system)") }
        if let shown = title.map({ tidy(plain($0)) }), !shown.isEmpty, shown != name { details.append("Page title “\(shown)”") }
        if (300..<400).contains(head.status), let to = head.fields["location"].flatMap(URL.init(string:)), let host = to.host() {
            details.append("Sends visitors to \(to.scheme.map { "\($0)://" } ?? "")\(host)")
        } else if head.status == 401 {
            details.append("Asks for a password")
        } else if head.status >= 400 {
            details.append("Answers with error \(head.status)")
        }
        return Finding("Web server", name: name, details: details)
    }

    /// The few entities titles use.
    private static func plain(_ html: String) -> String {
        [("&nbsp;", " "), ("&quot;", "\""), ("&#39;", "'"), ("&#039;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&ndash;", "–"), ("&mdash;", "—"), ("&middot;", "·"), ("&amp;", "&")]
            .reduce(html) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// Binary protocols whose servers speak first, or whose replies carry a mark of their own.
    private static func packet(_ b: [UInt8]) -> Finding? {
        if b.count > 3, b[0] == 0xFF, (0xFB...0xFE).contains(b[1]) { return telnet(b) }
        // A MySQL packet: 3 bytes of length, sequence 0, then the greeting (10) or an error (255).
        if b.count > 6, b[3] == 0, Int(b[0]) | Int(b[1]) << 8 | Int(b[2]) << 16 == b.count - 4 {
            if b[4] == 10, let end = b[5...].firstIndex(of: 0) {
                let version = String(decoding: b[5..<end], as: UTF8.self)
                return greeting("MySQL or MariaDB database", .mysql, [version], said: version)
            }
            if b[4] == 0xFF { return Finding("MySQL or MariaDB database", details: ["It turns this device away"]) }
        }
        if b.count >= 72, Array(b[4..<8]) == [0xFE, 0x53, 0x4D, 0x42] { return Finding("Windows file sharing (SMB)") }
        if b.count >= 11, b[0] == 3, b[1] == 0, b[5] == 0xD0 { return Finding("Remote Desktop") }
        return nil
    }

    private static func telnet(_ b: [UInt8]) -> Finding {
        var text: [UInt8] = [], i = 0
        while i < b.count {
            // Option negotiation: IAC, a verb and an option (RFC 854).
            if b[i] == 0xFF { i += 3 } else { text.append(b[i]); i += 1 }
        }
        let banner = String(decoding: text, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        var found = greeting("Telnet", .telnet, [banner], said: banner)
        found.warning = "Anything typed here, passwords too, travels unencrypted."
        return found
    }

    /// Replies that mean something only as the answer to what was sent.
    private static func answer(_ b: [UInt8], _ text: String, to port: ServicePort) -> Finding? {
        guard case .send(let sent) = port.hello else { return nil }
        switch sent {
        case Opening.dnsVersion:
            guard let reply = DNSReply(Array(b.dropFirst(2)), id: Opening.dnsID) else { return nil }
            let version = reply.answers.compactMap { if case .text(let t) = $0.value { tidy(t) } else { nil } }.first { !$0.isEmpty }
            return Finding("DNS server", details: version.map { ["It says “\($0)”"] } ?? [])
        case Opening.ldap:
            // A sequence holding message 1, and an entry or a result.
            guard b.first == 0x30, let id = b.prefix(8).firstIndex(of: 0x02), b.count > id + 3, b[id + 1] == 1, b[id + 2] == 1,
                  [0x64, 0x65].contains(b[id + 3]) else { return nil }
            // LDAP_CAP_ACTIVE_DIRECTORY_OID (MS-ADTS section 3.1.1.3.4.3.1).
            return Finding("Directory (LDAP)", name: text.contains("1.2.840.113556.1.4.800") ? "Active Directory" : nil)
        case Opening.sqlServer:
            guard b.count > 13, b[0] == 4, b[8] == 0 else { return nil }
            let at = 8 + Int(b[9]) << 8 + Int(b[10])
            guard b.count >= at + 4 else { return nil }
            let version = "\(b[at]).\(b[at + 1]).\(Int(b[at + 2]) << 8 | Int(b[at + 3]))"
            // https://learn.microsoft.com/en-us/troubleshoot/sql/releases/download-and-install-latest-updates
            // Azure SQL Database says 12 too, so that one isn't given a year.
            let year = [11: "2012", 13: "2016", 14: "2017", 15: "2019", 16: "2022", 17: "2025"][Int(b[at])]
            return Finding("Database", name: ["SQL Server", year].compactMap { $0 }.joined(separator: " "), details: ["Version \(version)"])
        case Opening.mqtt:
            guard b.count >= 4, b[0] == 0x20, b[1] == 2 else { return nil }
            return b[3] == 0 ? Finding("MQTT broker", warning: "It lets anyone in without a password.")
                : Finding("MQTT broker", details: [4, 5].contains(b[3]) ? ["Asks for a password"] : [])
        case Opening.postgres:
            guard b == [0x53] || b == [0x4E] else { return nil }
            return Finding("PostgreSQL database", details: [b == [0x53] ? "Offers TLS" : "Doesn't offer TLS"])
        case Opening.redis:
            if text.hasPrefix("+PONG") { return Finding("Redis database", warning: "It lets anyone in without a password.") }
            if text.hasPrefix("-NOAUTH") { return Finding("Redis database", details: ["Asks for a password"]) }
            return text.hasPrefix("-DENIED") ? Finding("Redis database", details: ["It turns this device away"]) : nil
        default: return nil
        }
    }
}

/// The start of an HTTP or RTSP reply, and its page's title.
private struct HTTPHead {
    let status: Int
    /// By lowercased name; the first of each.
    var fields: [String: String] = [:]
    var title: String?

    init?(_ text: String) {
        let text = text.replacingOccurrences(of: "\r\n", with: "\n")
        let end = text.range(of: "\n\n")
        let lines = text[..<(end?.lowerBound ?? text.endIndex)].split(separator: "\n")
        guard let status = lines.first?.split(separator: " ").dropFirst().first.flatMap({ Int($0) }) else { return nil }
        self.status = status
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].lowercased()
            if fields[name] == nil { fields[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces) }
        }
        if let end, let tag = text.range(of: "<title", options: .caseInsensitive, range: end.upperBound..<text.endIndex),
           let open = text.range(of: ">", range: tag.upperBound..<text.endIndex),
           let close = text.range(of: "</title", options: .caseInsensitive, range: open.upperBound..<text.endIndex) {
            title = text[open.upperBound..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
