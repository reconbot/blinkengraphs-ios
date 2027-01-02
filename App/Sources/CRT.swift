import SwiftUI

/// The picture tube a Theme with a `crt` draws on: the screen bows and shows its scanlines
/// (CRT.metal, ADR 0048).
struct Tube: Equatable, Sendable {
    /// Points, safe areas included.
    var screen = CGSize.zero
    /// The Style's `crt`, 0 to 1: the share of each effect below that shows.
    var strength = 1.0

    #if os(tvOS)
    private static let fullCurve = CGSize(width: 0.05, height: 0.075)
    private static let fullFringe = 1.5, fullCorner = 70.0, fullVignette = 0.35
    static let pitch = 5.0
    #else
    // The shader moves the picture, not where a tap lands, so a phone bows only a few points.
    private static let fullCurve = CGSize(width: 0.012, height: 0.02)
    private static let fullFringe = 0.5, fullCorner = 40.0, fullVignette = 0.3
    // Finer, and a phone's pixels are too small to show the lines as lines; coarser, and they cut captions.
    static let pitch = 3.0
    #endif
    private static let fullGap = 0.42, fullBurn = 0.35, fullBand = 0.13

    var curve: CGSize { CGSize(width: Self.fullCurve.width * strength, height: Self.fullCurve.height * strength) }
    var fringe: Double { Self.fullFringe * strength }
    var corner: Double { Self.fullCorner * strength }
    /// How much of the light the gap between two scanlines takes.
    var gap: Double { Self.fullGap * strength }
    var burn: Double { Self.fullBurn * strength }
    var band: Double { Self.fullBand * strength }
    /// How much of a graph line's light is gone by its oldest end.
    var fade: Double { 0.85 * strength }
    /// How bright the trail a scrolled mark leaves is, where it starts.
    var trail: Double { 0.3 * strength }
    /// The longest trail, in points: past it, the shader's samples stand apart and show as copies.
    static let longestTrail = 44.0
    var vignette: Double { Self.fullVignette * strength }

    /// How much wider the Theme's glow spreads. In the shader, a bloom of a few samples showed as ghost
    /// copies of the text.
    static func bloom(_ strength: Double) -> Double { 1 + 0.7 * strength }

    /// How far from a pixel the tube reads: the bend at the screen's edge, and the fringe.
    var reach: CGSize {
        CGSize(width: screen.width / 2 * curve.width + fringe + 1,
               height: screen.height / 2 * curve.height + 1 + Self.longestTrail)
    }
}

extension EnvironmentValues {
    /// The tube everything is drawn on; nil for a flat Theme.
    @Entry var tube: Tube?
    /// For screenshots, which can't catch a scroll: every view on the tube has just moved up this far.
    @Entry var trailPreview: Double?
}

/// Lays the glass over a whole window and tells the views under it which tube they are on.
struct CRTScreen: ViewModifier {
    /// The Style's `crt`; 0 is flat.
    let strength: Double
    @Environment(\.palette) private var palette
    @State private var screen = CGSize.zero

    private var tube: Tube? { strength > 0 && screen.width > 0 ? Tube(screen: screen, strength: strength) : nil }

    func body(content: Content) -> some View {
        content
            .environment(\.tube, tube)
            .background {
                // Measured before it ignores the safe areas: outside, it reports the size without them.
                Color.clear.onGeometryChange(for: CGSize.self) { $0.size } action: { screen = $0 }.ignoresSafeArea()
            }
            .overlay {
                if let tube {
                    RollingBand(tube: tube)
                    Rectangle()
                        .colorEffect(ShaderLibrary.crtGlass(
                            .float2(tube.screen), .float2(tube.curve), .float(Tube.pitch), .float(tube.corner),
                            .float(tube.gap), .float(tube.vignette), .color(palette.text)))
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// A soft band of light that rolls down the picture at random moments, as on a screen filmed out of step
/// with it. A view of its own, under the glass, so that a pass redraws only itself, and nothing is drawn
/// between passes.
private struct RollingBand: View {
    let tube: Tube
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?

    /// The band's length, as a share of the screen's height.
    private static let tail = 0.16
    /// Seconds for one pass.
    private static let pass = 5.0

    var body: some View {
        ZStack {
            if ScreenshotRun.requested {
                band(head: 0.35)
            } else if let start {
                // 30 frames a second: it moves a few points in each, and has no edge sharp enough to judder.
                TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                    band(head: context.date.timeIntervalSince(start) / Self.pass * (1 + 2 * Self.tail))
                }
            }
        }
        .task(id: reduceMotion) {
            start = nil
            if !reduceMotion && !ScreenshotRun.requested { await roll() }
        }
    }

    private func band(head: Double) -> some View {
        Rectangle()
            .colorEffect(ShaderLibrary.crtBand(
                .float2(tube.screen), .float2(tube.curve), .color(palette.text),
                .float(head), .float(Self.tail), .float(tube.band)))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func roll() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(.random(in: 3...12)))
            start = .now
            try? await Task.sleep(for: .seconds(Self.pass))
            start = nil
        }
    }
}

private struct OnTube: ViewModifier {
    @Environment(\.tube) private var tube
    @Environment(\.trailPreview) private var preview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the view's top was a moment ago. It follows the real one late, and the trail is the distance
    /// between them, so it grows with speed and closes when the scroll stops.
    @State private var late: Double?
    @Environment(\.dynamicTypeSize) private var size

    @ViewBuilder func body(content: Content) -> some View {
        // At these sizes the Verdict's steps are taller than a layer effect can draw, switched off too: all of it came out empty.
        if size.isAccessibilitySize { content } else { bent(content) }
    }

    @ViewBuilder private func bent(_ content: Content) -> some View {
        let trails = tube != nil && !reduceMotion && !ScreenshotRun.requested
        content
            .modifier(Bent(tube: tube, late: late ?? 0, trails: trails && late != nil, preview: preview))
            .onGeometryChange(for: Double?.self) { trails ? $0.frame(in: .global).minY : nil } action: { top in
                if late == nil || top == nil { late = top } else { withAnimation(.smooth(duration: 0.22)) { late = top } }
            }
    }
}

/// Animatable, so SwiftUI redraws the trail on each frame until it closes, and not after.
private struct Bent: ViewModifier, Animatable {
    let tube: Tube?
    var late: Double
    let trails: Bool
    let preview: Double?

    nonisolated var animatableData: Double {
        get { late }
        set { late = newValue }
    }

    func body(content: Content) -> some View {
        // Only `late` moves by this animation; the bend must stay with the view.
        content.transaction { $0.animation = nil } body: { view in
            view.visualEffect { [tube, late, trails, preview] content, proxy in
                let origin = proxy.frame(in: .global).origin
                let on = tube.map { $0.screen.width > 1 } ?? false
                let tube = tube ?? Tube(screen: CGSize(width: 1, height: 1))
                let trail = preview ?? (trails ? late - origin.y : 0)
                return content.layerEffect(
                    ShaderLibrary.crtTube(
                        .float2(origin), .float2(tube.screen), .float2(tube.curve), .float(tube.fringe),
                        .float(Tube.pitch), .float(tube.burn),
                        .float(min(Tube.longestTrail, max(-Tube.longestTrail, trail))), .float(tube.trail)),
                    maxSampleOffset: tube.reach, isEnabled: on)
            }
        }
    }
}

extension View {
    /// Bends this view with the tube it is on. Not for a view that holds a text field, a system
    /// picker or another UIKit view: SwiftUI draws a placeholder in place of those, on a flat Theme too
    /// (https://developer.apple.com/documentation/swiftui/view/layereffect(_:maxsampleoffset:isenabled:)).
    func onTube() -> some View { modifier(OnTube()) }
}
