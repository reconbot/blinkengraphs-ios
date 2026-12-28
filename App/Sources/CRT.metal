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

// The view at `origin` on the screen, bent, with a wide bloom and its red and blue pulled apart.
[[stitchable]] half4 crtTube(float2 position, SwiftUI::Layer layer, float2 origin, float2 screen,
                             float2 curve, float bloom, float fringe) {
    float2 at = bend(position + origin, screen, curve) - origin;
    half4 color = layer.sample(at);
    color.r = layer.sample(at + float2(fringe, 0)).r;
    color.b = layer.sample(at - float2(fringe, 0)).b;
    half4 halo = half4(0);
    for (int i = 0; i < 8; i++) {
        float angle = i * M_PI_F / 4;
        // Two rings, turned so their taps don't line up.
        halo += layer.sample(at + bloom * float2(cos(angle), sin(angle)));
        halo += layer.sample(at + bloom / 2 * float2(cos(angle + M_PI_F / 8), sin(angle + M_PI_F / 8)));
    }
    halo *= 0.45h / 16;
    // Screen blend: lights the dark around a mark without washing the mark out.
    return color + halo * (1.0h - color);
}

// What lies over the picture: scanlines, a dimmer edge, and black past the glass's round corners.
// Drawn once and kept, since nothing here moves.
[[stitchable]] half4 crtGlass(float2 position, half4 color, float2 screen, float2 curve,
                              float pitch, float corner, float scanline, float vignette) {
    float2 at = bend(position, screen, curve);
    float2 p = position / screen * 2 - 1;
    float light = 1 - scanline * (0.5 + 0.5 * cos(2 * M_PI_F * at.y / pitch));
    light *= 1 - vignette * pow(saturate(dot(p, p) / 2), 1.5);
    float2 past = max(abs(at - screen / 2) - (screen / 2 - corner), float2(0));
    float glass = saturate(corner - length(past) + 0.5);
    // The phosphor's own faint light, so the glass shows against the black past it.
    half3 phosphor = half3(0.010, 0.030, 0.014) * half(glass);
    return half4(phosphor, half(1 - light * glass));
}
