import Foundation

/// A reading written out field by field for the debug report, whatever its type, so that a new field is in the
/// report without anyone adding it.
public enum Outline {
    /// Of one list. A domain can have thousands of names.
    static let mostItems = 100
    static let mostLines = 2000
    private static let deepest = 10

    /// `-` stands for what is absent or not known yet.
    public static func text(_ value: Any) -> String {
        var out: [String] = []
        add(nil, value, 1, &out)
        return out.joined(separator: "\n")
    }

    private static func add(_ label: String?, _ value: Any, _ depth: Int, _ out: inout [String]) {
        guard out.count < mostLines else { return }
        let indent = String(repeating: "  ", count: depth), name = label.map { "\($0): " } ?? ""
        if let line = line(value) { return out.append(indent + name + line) }
        guard depth < deepest else { return out.append("\(indent)\(name)…") }
        let mirror = Mirror(reflecting: value)
        switch mirror.displayStyle {
        case .optional:
            add(label, mirror.children.first!.value, depth, &out)
        case .enum:
            // One child: the case, holding what came with it.
            let child = mirror.children.first!, title = child.label ?? ""
            if let line = line(child.value) { return out.append("\(indent)\(name)\(title) \(line)") }
            out.append("\(indent)\(name)\(title)")
            add(nil, child.value, depth + 1, &out)
        case .dictionary:
            if let label { out.append("\(indent)\(label): \(mirror.children.count)") }
            let pairs = mirror.children.map { Mirror(reflecting: $0.value).children.map(\.value) }.map { (key: "\($0[0])".printable(300, lines: 1), value: $0[1]) }
            for pair in pairs.sorted(by: { $0.key.compare($1.key, options: .numeric) == .orderedAscending }).prefix(mostItems) { add(pair.key, pair.value, depth + 1, &out) }
        case .collection, .set:
            if let label { out.append("\(indent)\(label): \(mirror.children.count)") }
            for item in mirror.children.prefix(mostItems) { add("•", item.value, depth + 1, &out) }
            if mirror.children.count > mostItems { out.append("\(indent)  and \(mirror.children.count - mostItems) more") }
        default:
            if let label { out.append("\(indent)\(label)") }
            for child in mirror.children { add(child.label, child.value, label == nil ? depth : depth + 1, &out) }
        }
    }

    /// Nil for what takes more than one line.
    private static func line(_ value: Any) -> String? {
        switch value {
        case let s as String: return s.isEmpty ? "\"\"" : s.printable(1000, lines: 1)
        case let d as Date: return ISO8601DateFormatter().string(from: d)
        case let d as Double: return String(format: "%.1f", d)
        case let d as Data: return "\(d.count) bytes"
        // Any empty array casts to one.
        case let b as [UInt8] where type(of: value) == [UInt8].self: return "\(b.count) bytes"
        case let u as URL: return u.absoluteString.printable(1000, lines: 1)
        default: break
        }
        let mirror = Mirror(reflecting: value)
        guard mirror.children.isEmpty else {
            if mirror.displayStyle == .optional { return line(mirror.children.first!.value) }
            return nil
        }
        switch mirror.displayStyle {
        case .optional: return "-"
        case .collection, .set, .dictionary: return "none"
        default: return "\(value)".printable(1000, lines: 1)
        }
    }
}
