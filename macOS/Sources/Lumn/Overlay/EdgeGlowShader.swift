import Foundation
import simd

struct GlowUniforms {
    var resolution: SIMD2<Float>
    var primaryColor: SIMD3<Float>
    var _pad0: Float = 0
    var secondaryColor: SIMD3<Float>
    var _pad1: Float = 0
    var phase: Float              // Ease-in-out orbiting head angle (radians, 0 .. 2pi)
    var thickness: Float          // 0.0 ... 1.0
    var glowIntensity: Float      // 0.0 ... 1.0
    var audioBass: Float          // 0.0 ... 1.0
    var audioMid: Float           // 0.0 ... 1.0
    var beatPulse: Float          // 0.0 ... 1.0
    var twoColors: Float          // 1.0 = 2 colors (60/40), 0.0 = 1 color
    var animationMode: Float      // 0 = musicSync, 1 = breathing, 2 = still
    var notchEnabled: Float       // 1.0 = curve around top notch
    var notchWidthNorm: Float     // normalized width of notch
    var notchHeightNorm: Float    // normalized height of notch
    var masterOpacity: Float      // 0.0 ... 1.0 smooth fade in/out
}

enum EdgeGlowShaderSource {
    static let msl: String = """
    #include <metal_stdlib>
    using namespace metal;

    struct GlowUniforms {
        float2 resolution;
        float3 primaryColor;
        float _pad0;
        float3 secondaryColor;
        float _pad1;
        float phase;
        float thickness;
        float glowIntensity;
        float audioBass;
        float audioMid;
        float beatPulse;
        float twoColors;
        float animationMode;
        float notchEnabled;
        float notchWidthNorm;
        float notchHeightNorm;
        float masterOpacity;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut lumn_vertex(uint vid [[vertex_id]]) {
        float2 positions[3] = {
            float2(-1.0, -1.0),
            float2( 3.0, -1.0),
            float2(-1.0,  3.0)
        };
        VertexOut out;
        out.position = float4(positions[vid], 0.0, 1.0);
        out.uv = positions[vid] * 0.5 + 0.5;
        return out;
    }

    float sdRoundedBox(float2 p, float2 b, float r) {
        float2 q = abs(p) - b + r;
        return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
    }

    // Wrap angle difference cleanly into [-PI, PI]
    float wrapPi(float a) {
        const float TWO_PI = 6.28318530718;
        const float PI = 3.14159265359;
        return fmod(a + PI + TWO_PI * 100.0, TWO_PI) - PI;
    }

    fragment float4 lumn_fragment(VertexOut in [[stage_in]],
                                  constant GlowUniforms &u [[buffer(0)]]) {
        if (u.masterOpacity <= 0.001) {
            return float4(0.0);
        }

        float2 res = max(u.resolution, float2(1.0));
        float minDim = min(res.x, res.y);
        float2 px = in.uv * res;
        float2 center = res * 0.5;
        float2 p = px - center;

        float cornerRadius = min(22.0, minDim * 0.02);
        float dBox = -sdRoundedBox(p, center, cornerRadius);

        float distFromEdge = max(0.0, dBox);
        if (u.notchEnabled > 0.5) {
            float notchW = max(180.0, u.notchWidthNorm * res.x) * 0.5;
            float notchH = max(32.0, u.notchHeightNorm * res.y);
            float2 notchCenter = float2(0.0, center.y - notchH * 0.5);
            float dNotch = sdRoundedBox(p - notchCenter, float2(notchW, notchH * 0.5 + 6.0), 14.0);
            float k = 18.0;
            float h = clamp(0.5 + 0.5 * (dNotch - distFromEdge) / k, 0.0, 1.0);
            distFromEdge = mix(dNotch, distFromEdge, h) - k * h * (1.0 - h);
            distFromEdge = max(0.0, distFromEdge);
        }

        // Normalized perimeter angle around the screen (clockwise rotation with phase)
        float2 normP = p / center;
        float angle = atan2(normP.y, normP.x);

        float dynamicBoost = 0.0;
        if (u.animationMode < 0.5) {
            dynamicBoost = u.audioBass * 0.45 + u.beatPulse * 0.65;
        } else if (u.animationMode < 1.5) {
            dynamicBoost = (0.5 + 0.5 * sin(u.phase)) * 0.35;
        } else {
            dynamicBoost = 0.15;
        }

        // Orbiting "loading arc" mask along the perimeter (NOT 100% lit all around!)
        // In Still mode, lights softly around the whole border; in Music Sync / Breathing,
        // a concentrated luminous arc sweeps/orbits cleanly around the edges with dark space behind it.
        float arcMask = 1.0;
        float colorPos = 0.0;

        if (u.animationMode < 1.5) {
            // Signed angular offset from the orbiting head (negative = trailing tail, positive = leading edge)
            float rel = wrapPi(angle + u.phase);

            // Arc length expands smoothly on beats (like a dynamic loading ribbon)
            float leadSoft = 0.58 + dynamicBoost * 0.24;
            float tailLen  = 1.85 + dynamicBoost * 0.65; // ~35-48% of perimeter lit, rest stays dark!

            // Asymmetric comet/loading-arc profile: crisp smooth leading edge, silky fading tail
            float leadMask = 1.0 - smoothstep(0.0, leadSoft, rel);
            float tailMask = smoothstep(-tailLen, -0.15, rel);
            float primaryArc = (rel >= 0.0) ? leadMask : tailMask;

            // Subtle faint ambient echo on opposite side only during strong beats (keeps contrast high)
            float oppRel = abs(wrapPi(rel - 3.14159265));
            float subtleOpposite = (1.0 - smoothstep(0.0, 1.15, oppRel)) * (0.08 + u.beatPulse * 0.22);

            arcMask = clamp(primaryArc + subtleOpposite, 0.0, 1.0);

            // Smooth color transition from Primary (leading 60%) to Secondary (trailing 40%) inside the arc
            colorPos = smoothstep(0.35, -tailLen * 0.78, rel);
        } else {
            colorPos = 0.5 + 0.5 * cos(angle - 0.6);
        }

        float baseThick = mix(6.0, 40.0, u.thickness);
        float reactiveThick = baseThick * (0.75 + 0.55 * arcMask) * (1.0 + dynamicBoost * 0.55);
        float spread = mix(20.0, 145.0, u.glowIntensity) * (0.70 + 0.50 * arcMask) * (1.0 + dynamicBoost * 0.45);

        // Crisp neon bezel rim + silky atmospheric bloom
        float coreRim = exp(-pow(distFromEdge / max(3.5, reactiveThick * 0.42), 1.55));
        float wideBloom = exp(-distFromEdge / max(12.0, spread * 0.46)) * (0.42 + 0.58 * u.glowIntensity);

        float3 col = (u.twoColors > 0.5)
            ? mix(u.primaryColor, u.secondaryColor, colorPos)
            : u.primaryColor;

        // Luminous hot core along the leading edge of the orbiting arc
        float hotHighlight = coreRim * coreRim * arcMask * (0.20 + u.beatPulse * 0.30);
        float3 finalRGB = col * (0.98 + dynamicBoost * 0.38) + float3(hotHighlight * 0.52);

        float intensity = clamp(coreRim * 0.94 + wideBloom * 0.62, 0.0, 1.0) * arcMask;
        float alpha = intensity * (0.38 + 0.62 * u.glowIntensity) * u.masterOpacity;

        return float4(finalRGB * alpha, alpha);
    }
    """
}
