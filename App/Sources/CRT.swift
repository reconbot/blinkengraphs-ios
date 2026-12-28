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
    private static let fullFringe = 1.5, fullCorner = 70.0, fullScanline = 0.22, fullVignette = 0.35
    static let pitch = 4.0
    #else
    // The shader moves the picture, not where a tap lands, so a phone bows only a few points.
    private static let fullCurve = CGSize(width: 0.012, height: 0.02)
    private static let fullFringe = 0.5, fullCorner = 40.0, fullScanline = 0.18, fullVignette = 0.3
    static let pitch = 2.0
    #endif

    var curve: CGSize { CGSize(width: Self.fullCurve.width * strength, height: Self.fullCurve.height * strength) }
    var fringe: Double { Self.fullFringe * strength }
    var corner: Double { Self.fullCorner * strength }
    var scanline: Double { Self.fullScanline * strength }
    var vignette: Double { Self.fullVignette * strength }

    /// How much wider the Theme's glow spreads. In the shader, a bloom of a few samples showed as ghost
    /// copies of the text.
    static func bloom(_ strength: Double) -> Double { 1 + 0.7 * strength }

    /// How far from a pixel the tube reads: the bend at the screen's edge, and the fringe.
    var reach: CGSize {
        CGSize(width: screen.width / 2 * curve.width + fringe + 1,
               height: screen.height / 2 * curve.height + 1)
    }
}

extension EnvironmentValues {
    /// The tube everything is drawn on; nil for a flat Theme.
    @Entry var tube: Tube?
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
                    Rectangle()
                        .colorEffect(ShaderLibrary.crtGlass(
                            .float2(tube.screen), .float2(tube.curve), .float(Tube.pitch), .float(tube.corner),
                            .float(tube.scanline), .float(tube.vignette), .color(palette.text)))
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
                    .float2(origin), .float2(tube.screen), .float2(tube.curve), .float(tube.fringe)),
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
