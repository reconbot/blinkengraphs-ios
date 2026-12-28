#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// A picture tube's face. `curve` is how far each axis bows, as a share of half the screen, and
// both functions bend by the same field, so views drawn one at a time line up as one picture.
static float2 bend(float2 screenPoint, float2 screen, float2 curve) {
    float2 p = screenPoint / screen * 2 - 1;
    // Past the glass, a scrolled view keeps the edge's bend; growing further would tear it.
    float2 q = min(p * p, float2(1));
    return (p * (1 + curve * q.yx) + 1) / 2 * screen;
}

// A scanline's light at `y` points down the bent screen: 1 along its middle, near 0 in the gap to the
// next. A soft peak, not a square wave: a tube's beam fades to its sides, and hard edges shimmer when bent.
static float beam(float y, float pitch) {
    float off = abs(fract(y / pitch) - 0.5) * 2;
    return exp(-2.2 * off * off);
}

// The view at `origin` on the screen, bent, with its red and blue pulled apart. `burn` is how far a
// bright mark goes toward white along the middle of a scanline. The view was `trail` points lower a moment
// ago, and its marks still glow over the way they came, at `glow` of their light and less further back.
[[stitchable]] half4 crtTube(float2 position, SwiftUI::Layer layer, float2 origin, float2 screen,
                             float2 curve, float fringe, float pitch, float burn,
                             float trail, float glow) {
    float2 onScreen = bend(position + origin, screen, curve);
    float2 at = onScreen - origin;
    half4 color = layer.sample(at);
    color.r = layer.sample(at + float2(fringe, 0)).r;
    color.b = layer.sample(at - float2(fringe, 0)).b;
    // Squared, so dim marks and the cards' own color stay as they are.
    half bright = max(color.r, max(color.g, color.b));
    color.rgb += half(burn * beam(onScreen.y, pitch)) * bright * bright * max(color.a - color.rgb, 0.0h);
    if (abs(trail) > 0.5) {
        const int samples = 16;
        half3 left = 0;
        for (int i = 1; i <= samples; i++) {
            float back = float(i) / samples;
            half3 was = layer.sample(at - float2(0, trail * back)).rgb;
            // Only bright marks leave one: a card's own color would smear its edge.
            left = max(left, was * max(was.r, max(was.g, was.b)) * half(glow * exp(-2.2 * back)));
        }
        color.rgb = max(color.rgb, left);
        color.a = max(color.a, max(color.r, max(color.g, color.b)));
    }
    return color;
}

// What lies over the picture: the gaps between scanlines, a dimmer edge, and black past the glass's
// round corners. Drawn once and kept, since nothing here moves.
[[stitchable]] half4 crtGlass(float2 position, half4 color, float2 screen, float2 curve,
                              float pitch, float corner, float gap, float vignette,
                              half4 lit) {
    float2 at = bend(position, screen, curve);
    float2 p = position / screen * 2 - 1;
    float line = beam(at.y, pitch);
    float outward = saturate(dot(p, p) / 2);
    float light = (1 - gap * (1 - line)) * (1 - vignette * pow(outward, 1.5));
    float2 past = max(abs(at - screen / 2) - (screen / 2 - corner), float2(0));
    float glass = saturate(corner - length(past) + 0.5);
    // The phosphor's own faint light: without it black hides the scanlines wherever nothing is drawn.
    half3 phosphor = lit.rgb * half(0.07 * line * (1 - 0.6 * outward) * glass);
    return half4(phosphor, half(1 - light * glass));
}

// A band of light rolling down the screen, bent with the picture: sharp where it leads, fading out
// behind. `head` is its leading edge and `tail` its length, as shares of the screen's height.
[[stitchable]] half4 crtBand(float2 position, half4 color, float2 screen, float2 curve, half4 lit,
                             float head, float tail, float strength) {
    float behind = head * screen.y - bend(position, screen, curve).y;
    float light = strength * saturate(behind / 3) * exp(-3 * max(behind, 0.0) / (tail * screen.y));
    return half4(lit.rgb, 1) * half(light);
}
