import SwiftUI

/// PRIVACY.md. App Review Guideline 5.1.1(i) wants it reachable inside the app as well as in
/// App Store Connect: https://developer.apple.com/app-store/review/guidelines/#privacy
enum PrivacyPolicy {
    /// Also entered in App Store Connect and TestFlight, so the file can't move.
    static let url = URL(string: "https://github.com/reconbot/blinkengraphs-ios/blob/main/PRIVACY.md")!
}

#if os(tvOS)
/// The policy as text, from the PRIVACY.md this build shipped with: tvOS has no browser.
struct PrivacyPolicyView: View {
    @Environment(\.palette) private var palette

    private struct Paragraph: Identifiable {
        let id: Int
        let text: String
        let isHeading: Bool
    }

    private let paragraphs: [Paragraph] = {
        let file = Bundle.main.url(forResource: "PRIVACY", withExtension: "md")
        let text = file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? PrivacyPolicy.url.absoluteString
        // The "# " title is the screen's own title.
        let lines = text.split(separator: "\n").filter { !$0.hasPrefix("# ") }
        return lines.enumerated().map { i, line in
            if line.hasPrefix("## ") { return Paragraph(id: i, text: String(line.dropFirst(3)), isHeading: true) }
            if line.hasPrefix("- ") { return Paragraph(id: i, text: "• " + line.dropFirst(2), isHeading: false) }
            return Paragraph(id: i, text: String(line), isHeading: false)
        }
    }()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(paragraphs) { PolicyParagraph(text: $0.text, isHeading: $0.isHeading) }
            }
            .frame(maxWidth: 1300)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Privacy Policy")
    }
}

/// Focusable, because the remote scrolls only by moving focus.
private struct PolicyParagraph: View {
    let text: String
    let isHeading: Bool
    @FocusState private var focused: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        Text(text)
            .font(isHeading ? .headline : .body)
            .foregroundStyle(palette.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 12).fill(palette.card).opacity(focused ? 1 : 0))
            .focusable()
            .focused($focused)
    }
}
#endif
