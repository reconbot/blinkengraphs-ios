import ActivityKit
import SwiftUI
import WidgetKit

@main
struct VerdictWidgets: WidgetBundle {
    var body: some Widget { VerdictLiveActivity() }
}

/// The Verdict on the Lock Screen, in the Dynamic Island and on the CarPlay Dashboard (ADR 0024).
/// CarPlay draws the `.small` family; without it, it would fall back to the compact views.
/// https://developer.apple.com/videos/play/wwdc2025/216/
struct VerdictLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: VerdictActivityAttributes.self) { context in
            VerdictActivityView(state: context.state, stale: context.isStale)
                .activityBackgroundTint(.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: s.symbol).font(.title2).foregroundStyle(s.tint)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title).font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(s.tint)
                        Text(context.isStale ? "Stale: open blinkengraphs" : s.headline).font(.headline).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    UpdatedLine(state: s, stale: context.isStale)
                }
            } compactLeading: {
                Image(systemName: s.symbol).foregroundStyle(context.isStale ? .gray : s.tint)
            } compactTrailing: {
                Text(context.isStale ? "Stale" : s.short).font(.caption2.weight(.semibold)).lineLimit(1)
                    .foregroundStyle(context.isStale ? .gray : s.tint)
            } minimal: {
                Image(systemName: s.symbol).foregroundStyle(context.isStale ? .gray : s.tint)
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

/// The Lock Screen view, and the `.small` one CarPlay and the Watch Smart Stack draw.
private struct VerdictActivityView: View {
    let state: VerdictActivityAttributes.ContentState
    let stale: Bool
    @Environment(\.activityFamily) private var family

    var body: some View {
        let tint = stale ? Color.gray : state.tint
        HStack(alignment: .top, spacing: family == .small ? 8 : 12) {
            Image(systemName: state.symbol)
                .font(family == .small ? .title3 : .title)
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.title)
                    .font(.caption.weight(.semibold)).textCase(.uppercase)
                    .foregroundStyle(tint).lineLimit(1)
                Text(stale ? "Stale: open blinkengraphs" : state.headline)
                    .font(family == .small ? .subheadline.weight(.semibold) : .headline)
                    .foregroundStyle(.white)
                    .lineLimit(family == .small ? 3 : 2)
                    .minimumScaleFactor(0.8)
                if family != .small { UpdatedLine(state: state, stale: stale) }
            }
            Spacer(minLength: 0)
        }
        .padding(family == .small ? 8 : 16)
        .accessibilityElement(children: .combine)
    }
}

private struct UpdatedLine: View {
    let state: VerdictActivityAttributes.ContentState
    let stale: Bool

    var body: some View {
        HStack(spacing: 4) {
            if state.more > 0 { Text("+\(state.more) more ·") }
            Text(stale ? "Last update" : "Updated")
            Text(state.at, style: .relative)
            Text("ago")
        }
        .font(.caption2).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
    }
}

extension VerdictActivityAttributes.ContentState {
    var tint: Color { Color(red: red, green: green, blue: blue) }

    /// Matches the app's Verdict banner.
    var symbol: String {
        switch severity {
        case "crit": "xmark.octagon.fill"
        case "warn": "exclamationmark.triangle.fill"
        case "off": "pause.circle"
        default: "checkmark.seal.fill"
        }
    }

    /// The domain alone, for the Dynamic Island's narrow trailing slot.
    var short: String { title.components(separatedBy: " · ").last ?? title }
}
