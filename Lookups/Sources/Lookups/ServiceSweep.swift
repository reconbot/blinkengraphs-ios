/// What came of trying one port.
public enum PortReading: Equatable, Sendable {
    case open(Service)
    /// The host answered that nothing listens there.
    case closed
    /// Nothing came back: a firewall there, or this network, dropped it.
    case silent
    /// Local Network access is off, so iOS sent nothing.
    case denied
    /// The name has no address.
    case noAddress
}

/// Every port tried on one host.
public struct ServiceSweep: Equatable, Sendable {
    public private(set) var readings: [UInt16: PortReading] = [:]
    public let total: Int

    public init(total: Int) { self.total = total }

    public mutating func set(_ port: UInt16, _ reading: PortReading) { readings[port] = reading }

    public var isDone: Bool { readings.count == total }

    public var services: [Service] {
        readings.values.compactMap { if case .open(let s) = $0 { s } else { nil } }.sorted { $0.port < $1.port }
    }

    public func ports(_ reading: PortReading) -> [UInt16] { readings.filter { $0.value == reading }.keys.sorted() }

    /// Nearly every port "open" and few saying what they are: a proxy, VPN or firewall is accepting the
    /// connections, so they say nothing of the host.
    public var isIntercepted: Bool {
        let open = services
        return isDone && open.count * 10 >= total * 8 && open.count { $0.identified } * 3 < open.count
    }

    /// Nil until every port has been tried.
    public func headline(_ host: String) -> Headline? {
        guard isDone else { return nil }
        let open = services
        if isIntercepted {
            return Headline(.unknown, "Can't tell what's open", "Something on the way, such as a VPN or firewall, accepts every connection.")
        }
        if open.isEmpty {
            if !ports(.denied).isEmpty { return Headline(.unknown, "Local Network is off", "Allow it in Settings, Privacy & Security, Local Network.") }
            if !ports(.noAddress).isEmpty { return Headline(.unknown, "No address", "\(host) has no address to connect to.") }
            if ports(.closed).isEmpty { return Headline(.unknown, "Nothing answered", "\(host) may be off, or a firewall may be hiding it.") }
            return Headline(.fine, "No services found", "\(host) answers, but none of the \(total) common ports is open.")
        }
        let warned = open.filter { $0.warning != nil }
        let title = open.count == 1 ? "1 service found" : "\(open.count) services found"
        return warned.isEmpty ? Headline(.fine, title, "Of \(total) common ports on \(host).")
            : Headline(.warn, title, "Look at \(warned.map { "\($0.name) on port \($0.port)" }.joined(separator: " and ")).")
    }
}
