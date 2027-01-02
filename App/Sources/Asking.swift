import Lookups
import SwiftUI

/// How a card's lookups stand, and how to ask for them again (ADR 0058).
struct Asking {
    let status: Status
    let again: @MainActor () -> Void

    struct Status {
        var isAsking = false
        /// Something went unanswered the last time.
        var hasGaps = false
        /// Set when that is why an earlier answer is still shown: when it came.
        var keptFrom: Date?
    }
}

extension LookupPage {
    /// For a card that shows these parts.
    func asking(_ parts: Part...) -> Asking {
        let s = status(parts)
        return Asking(status: .init(isAsking: s.isAsking, hasGaps: s.hasGaps, keptFrom: s.keptFrom)) { Task { await self.load(parts) } }
    }
}

#if os(iOS)
/// Asks for one card's lookups again. Filled where something went unanswered, and a spinner while asking.
struct AskAgain: View {
    let title: String
    let asking: Asking
    @Environment(\.palette) private var palette

    var body: some View {
        let status = asking.status
        Button(action: asking.again) {
            ZStack {
                if status.isAsking {
                    ProgressView().controlSize(.small).tint(palette.textWeak)
                } else {
                    Image(systemName: status.hasGaps ? "arrow.clockwise.circle.fill" : "arrow.clockwise").font(status.hasGaps ? .body : .footnote.weight(.semibold)).symbolSize()
                        .foregroundStyle(status.hasGaps ? palette.color("color.section.network") : palette.textWeak)
                }
            }
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(status.isAsking)
        // Room for a finger without a taller header.
        .padding(.vertical, -14).padding(.horizontal, -12)
        .accessibilityLabel("Look up \(title) again")
        .accessibilityValue(status.isAsking ? "Looking up" : status.hasGaps ? "Some of it went unanswered" : "")
    }
}
#endif
