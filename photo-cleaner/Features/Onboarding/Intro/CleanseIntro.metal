#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Launch intro: the junk photos crumble into brand-blue grains as the sweep line passes.

static float cleanseHash(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float cleanseNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float a = cleanseHash(i);
    float b = cleanseHash(i + float2(1, 0));
    float c = cleanseHash(i + float2(0, 1));
    float d = cleanseHash(i + float2(1, 1));
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float cleanseFbm(float2 p) {
    float value = 0.0;
    float amplitude = 0.5;
    for (int i = 0; i < 4; i++) {
        value += amplitude * cleanseNoise(p);
        p *= 2.03;
        amplitude *= 0.5;
    }
    return value;
}

/// Dissolves the layer behind a front moving down the screen.
///
/// - `front`: y of the beam, in the layer's points. Everything above it is burning or gone.
/// - `band`: how deep the burning zone is, in points.
/// - `grain`: size of the sand grains the photos crumble into, in points.
/// - `edgeA`, `edgeB`: the flat color of the crumbling edge (mixed by noise).
[[ stitchable ]] half4 cleanseDissolve(
    float2 position,
    SwiftUI::Layer layer,
    float front,
    float band,
    float grain,
    half4 edgeA,
    half4 edgeB
) {
    half4 color = layer.sample(position);
    if (color.a < 0.002h) { return color; }

    // Ragged front: large soft noise, so the edge eats into the photos unevenly.
    float n = cleanseFbm(position * 0.032);
    float e = (front - position.y) / band + (n - 0.5) * 1.6;

    half3 glow = mix(edgeA.rgb, edgeB.rgb, half(n));
    half3 rgb = color.rgb / max(color.a, 0.001h);

    // Ahead of the front the photos stay untouched (flat look: no light on them).
    if (e <= 0.0) { return color; }

    // Each grain blows away at its own moment, so the photo crumbles into sand.
    float g = cleanseHash(floor(position / grain));
    float death = 0.3 + 0.7 * g;
    if (e >= death) { return half4(0.0h); }

    float heat = smoothstep(0.0, death, e);
    float ember = smoothstep(death - 0.24, death, e);

    // Flat: the grains just turn the edge color before they go, no bright embers.
    rgb = mix(rgb, glow, half(max(heat * 0.7, ember)));
    half alpha = color.a * half(1.0 - ember * 0.25);
    return half4(min(rgb, half3(1.0h)) * alpha, alpha);
}
