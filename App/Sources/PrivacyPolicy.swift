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

    private static let text: String = {
        let file = Bundle.main.url(forResource: "PRIVACY", withExtension: "md")
        return file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? PrivacyPolicy.url.absoluteString
    }()

    var body: some View {
        ScrollingText(text: styled)
            .frame(maxWidth: 1300)
            .frame(maxWidth: .infinity)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Privacy Policy")
    }

    private var styled: NSAttributedString {
        let out = NSMutableAttributedString()
        // The "# " title is the screen's own title.
        for line in Self.text.split(separator: "\n") where !line.hasPrefix("# ") {
            let heading = line.hasPrefix("## "), item = line.hasPrefix("- ")
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = 20
            style.paragraphSpacingBefore = heading ? 24 : 0
            style.headIndent = item ? 28 : 0
            style.tabStops = [NSTextTab(textAlignment: .left, location: 28)]
            out.append(NSAttributedString(string: (heading ? String(line.dropFirst(3)) : item ? "•\t\(line.dropFirst(2))" : String(line)) + "\n", attributes: [
                .font: UIFont.preferredFont(forTextStyle: heading ? .headline : .body),
                .foregroundColor: UIColor(palette.text),
                .paragraphStyle: style,
            ]))
        }
        return out
    }
}

/// Text that the remote scrolls as one page. A SwiftUI ScrollView on tvOS moves only from one thing
/// that takes focus to the next; a text view scrolls under a swipe once its pan takes the remote's touches.
private struct ScrollingText: UIViewRepresentable {
    let text: NSAttributedString

    func makeUIView(context: Context) -> UITextView {
        let view = PagedTextView()
        view.backgroundColor = .clear
        view.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        view.textContainerInset = UIEdgeInsets(top: 40, left: 0, bottom: 80, right: 0)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        // Setting it again would lose the place.
        if view.attributedText != text { view.attributedText = text }
    }

    /// A press on the ring's top or bottom, or an older remote's arrow, moves most of a screen.
    private final class PagedTextView: UITextView {
        // Only the view with focus hears the remote.
        override var canBecomeFocused: Bool { true }

        init() {
            super.init(frame: .zero, textContainer: nil)
            // Off on tvOS, where text is for reading; without it the view never gets focus.
            isUserInteractionEnabled = true
            isSelectable = true
            for (press, action) in [(UIPress.PressType.upArrow, #selector(pageUp)), (.downArrow, #selector(pageDown))] {
                let tap = UITapGestureRecognizer(target: self, action: action)
                tap.allowedPressTypes = [NSNumber(value: press.rawValue)]
                addGestureRecognizer(tap)
            }
        }

        /// SwiftUI pushes this screen without moving focus to a UIKit view in it.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { UIFocusSystem.focusSystem(for: self)?.requestFocusUpdate(to: self) }
        }

        required init?(coder: NSCoder) { fatalError("Made in code only") }

        @objc private func pageUp() { page(-0.7) }
        @objc private func pageDown() { page(0.7) }

        private func page(_ screens: Double) {
            let top = -adjustedContentInset.top, bottom = max(top, contentSize.height + adjustedContentInset.bottom - bounds.height)
            let y = contentOffset.y + screens * bounds.height
            setContentOffset(CGPoint(x: contentOffset.x, y: min(max(y, top), bottom)), animated: true)
        }
    }
}
#endif
