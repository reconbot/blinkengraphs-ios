import SwiftUI

/// Hacker's picture tube: the screen bows and shows its scanlines (CRT.metal).
struct Tube: Equatable, Sendable {
    /// Points, safe areas included.
    var screen = CGSize.zero

    #if os(tvOS)
    static let curve = CGSize(width: 0.05, height: 0.075)
    static let fringe = 1.5, pitch = 4.0, corner = 70.0, scanline = 0.22, vignette = 0.35
    #else
    // The shader moves the picture, not where a tap lands, so a phone bows only a few points.
    static let curve = CGSize(width: 0.012, height: 0.02)
    static let fringe = 0.5, pitch = 2.0, corner = 40.0, scanline = 0.18, vignette = 0.3
    #endif

    /// How much wider the Theme's glow spreads. In the shader, a bloom of a few samples showed as ghost
    /// copies of the text.
    static let bloom = 1.7

    /// How far from a pixel the tube reads: the bend at the screen's edge, and the fringe.
    var reach: CGSize {
        CGSize(width: screen.width / 2 * Self.curve.width + Self.fringe + 1,
               height: screen.height / 2 * Self.curve.height + 1)
    }
}

extension EnvironmentValues {
    /// The tube everything is drawn on; nil for a flat Theme.
    @Entry var tube: Tube?
}

/// Lays the glass over a whole window and tells the views under it which tube they are on.
struct CRTScreen: ViewModifier {
    let on: Bool
    @State private var screen = CGSize.zero

    func body(content: Content) -> some View {
        content
            .environment(\.tube, on && screen.width > 0 ? Tube(screen: screen) : nil)
            .background {
                // Measured before it ignores the safe areas: outside, it reports the size without them.
                Color.clear.onGeometryChange(for: CGSize.self) { $0.size } action: { screen = $0 }.ignoresSafeArea()
            }
            .overlay {
                if on, screen.width > 0 {
                    Rectangle()
                        .colorEffect(ShaderLibrary.crtGlass(
                            .float2(screen), .float2(Tube.curve), .float(Tube.pitch), .float(Tube.corner),
                            .float(Tube.scanline), .float(Tube.vignette)))
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

private struct OnTube: ViewModifier {
    let on: Bool
    @Environment(\.tube) private var tube

    func body(content: Content) -> some View {
        content.visualEffect { [tube, on] content, proxy in
            let origin = proxy.frame(in: .global).origin
            let tube = tube ?? Tube(screen: CGSize(width: 1, height: 1))
            return content.layerEffect(
                ShaderLibrary.crtTube(
                    .float2(origin), .float2(tube.screen), .float2(Tube.curve), .float(Tube.fringe)),
                maxSampleOffset: tube.reach, isEnabled: on && tube.screen.width > 1)
        }
    }
}

extension View {
    /// Bends this view with the tube it is on. Not for a view that holds a text field, a system
    /// picker or another UIKit view: SwiftUI may draw a placeholder in place of those
    /// (https://developer.apple.com/documentation/swiftui/view/layereffect(_:maxsampleoffset:isenabled:)).
    func onTube(_ on: Bool = true) -> some View { modifier(OnTube(on: on)) }
}
