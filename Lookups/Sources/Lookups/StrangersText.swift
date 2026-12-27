/// Text a server sent, made fit to draw. It may be endless, turn the line around it right to left, or pile
/// hundreds of accents on one letter; Unicode's advice is https://www.unicode.org/reports/tr36/.
public extension String {
    /// Its first `lines` lines stay lines, other control characters become spaces, and characters that only steer
    /// the text around them go. Cut to `limit` scalars, since one Character can hold any number of those.
    func printable(_ limit: Int, lines: Int = 40) -> String {
        var out = String.UnicodeScalarView(), count = 0, marks = 0, breaks = 0
        for scalar in unicodeScalars {
            var kept = scalar
            switch scalar.properties.generalCategory {
            case .control where scalar == "\n" && breaks < lines - 1:
                breaks += 1
                marks = 0
            case .control, .lineSeparator, .paragraphSeparator:
                kept = " "
                marks = 0
            case .format, .unassigned, .privateUse, .surrogate: continue
            case .nonspacingMark, .enclosingMark:
                marks += 1
                // Vietnamese and vocalized Hebrew stack two or three.
                if marks > 4 { continue }
            default: marks = 0
            }
            guard count < limit else { return String(out) + "…" }
            out.append(kept)
            count += 1
        }
        return String(out)
    }

    /// One short line.
    var tidy: String {
        // Room for spaces that fold together.
        let line = printable(1000).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.unicodeScalars.count > 100 ? line.printable(100) : line
    }
}

public extension Collection<String> {
    /// "a, b, c", or its first few and how many more.
    func listed(_ most: Int = 12) -> String {
        count <= most ? joined(separator: ", ") : prefix(most).joined(separator: ", ") + " and \(count - most) more"
    }
}

/// How many of a domain's servers are looked at. Each is a connection of its own, and one DNS reply can name
/// thousands.
public let mostServers = 32
