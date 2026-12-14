import Foundation
import simd

// MARK: - Shader

let lightsShaderSource = """
struct Bulb { float2 pos; float angle; float size; float4 color; float style; };
struct BOut { float4 position [[position]]; float2 uv; float4 color; float style; };

// Quad hängt am Kabelpunkt pos und zeigt entlang angle (0 = nach unten)
vertex BOut bulbVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                       const device Bulb *bulbs [[buffer(0)]],
                       constant Uniforms &u [[buffer(1)]]) {
    const float2 corners[4] = { float2(-1,-1), float2(1,-1), float2(-1,1), float2(1,1) };
    Bulb b = bulbs[iid];
    float2 c = corners[vid];
    float2 axis = float2(sin(b.angle), -cos(b.angle));
    float2 right = float2(cos(b.angle), sin(b.angle));
    float halfW = b.size * 0.5;
    float halfH = b.size * 0.85;
    if (b.style > 2.5 && b.style < 3.5) { halfH = b.size * 0.5; }
    float2 p = b.pos + right * (c.x * halfW) + axis * ((c.y + 1.0) * halfH);
    BOut o;
    o.position = float4(p / u.viewSize * 2.0 - 1.0, 0.0, 1.0);
    o.uv = c;
    o.color = b.color;
    o.style = b.style;
    return o;
}

fragment float4 bulbFragment(BOut in [[stage_in]]) {
    float2 uv = in.uv;            // x: -1..1, y: -1 (Fassung) .. 1 (Spitze)
    int style = int(in.style + 0.5);
    float lit = in.color.a;
    float3 col = in.color.rgb;
    if (style == 4) { uv = (floor((uv * 0.5 + 0.5) * float2(5.0, 8.0)) + 0.5) / float2(5.0, 8.0) * 2.0 - 1.0; }

    // Fassung
    float socketEnd = (style == 1) ? -0.62 : -0.5;
    float socketW = (style == 1) ? 0.34 : 0.42;
    if (style != 3 && uv.y < socketEnd) {
        if (abs(uv.x) > socketW) discard_fragment();
        float sh = 0.6 + 0.4 * (1.0 - abs(uv.x) / socketW);
        float3 sc = float3(0.10, 0.22, 0.13) * sh;
        return float4(sc, 1.0);
    }

    float d;
    if (style == 1) {                    // Kugel
        d = length(float2(uv.x / 0.95, (uv.y - 0.22) / 0.78));
    } else if (style == 2) {             // Mini: schmal
        float rx = 0.5 * (1.0 - 0.3 * max(0.0, uv.y));
        d = length(float2(uv.x / max(rx, 0.05), (uv.y - 0.2) / 0.8));
    } else if (style == 3) {             // Lichterkette: kleiner Punkt
        d = length(uv) / 0.75;
    } else {                             // Klassisch / Pixel: Tropfenform
        float t = clamp((uv.y - 0.1) / 0.9, 0.0, 1.0);
        float rx = 0.95 * (1.0 - 0.55 * t * t);
        d = length(float2(uv.x / max(rx, 0.05), (uv.y - 0.12) / 0.88));
    }
    float aa = (style == 4) ? 0.0 : 0.12;
    float a = 1.0 - smoothstep(1.0 - aa, 1.0, d);
    if (a < 0.01) discard_fragment();

    float glow = 0.35 + 0.65 * lit;
    float3 glass = mix(col * 0.2, col * (0.62 + 0.25 * lit), glow);
    // heller Kern + Glanzpunkt
    float core = exp(-d * d * 3.0) * lit;
    glass += float3(1.0, 0.97, 0.9) * core * 0.3;
    float hl = exp(-dot(uv - float2(-0.35, -0.05), uv - float2(-0.35, -0.05)) * 18.0);
    glass += float3(1.0) * hl * 0.35;
    a *= 0.92;
    return float4(min(glass, float3(1.0)) * a, a);
}

// Weicher Lichtschein, additiv
fragment float4 glowFragment(BOut in [[stage_in]]) {
    float r2 = dot(in.uv, in.uv);
    float i = exp(-r2 * 3.6) * in.color.a * in.color.a * 0.22;
    if (i < 0.003) discard_fragment();
    return float4(in.color.rgb * i, i * 0.55);
}

vertex BOut glowVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                       const device Bulb *bulbs [[buffer(0)]],
                       constant Uniforms &u [[buffer(1)]]) {
    const float2 corners[4] = { float2(-1,-1), float2(1,-1), float2(-1,1), float2(1,1) };
    Bulb b = bulbs[iid];
    float2 c = corners[vid];
    float2 axis = float2(sin(b.angle), -cos(b.angle));
    float2 center = b.pos + axis * (b.size * ((b.style > 2.5 && b.style < 3.5) ? 0.5 : 1.0));
    float r = b.size * ((b.style > 2.5 && b.style < 3.5) ? 3.2 : 2.6);
    BOut o;
    o.position = float4((center + c * r) / u.viewSize * 2.0 - 1.0, 0.0, 1.0);
    o.uv = c;
    o.color = b.color;
    o.style = b.style;
    return o;
}

struct WOut { float4 position [[position]]; float alpha; };
vertex WOut wireVertex(uint vid [[vertex_id]], const device PileVertex *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    WOut o;
    o.position = float4(v[vid].pos / u.viewSize * 2.0 - 1.0, 0.0, 1.0);
    o.alpha = v[vid].alpha;
    return o;
}
fragment float4 wireFragment(WOut in [[stage_in]]) {
    float a = 0.7 * in.alpha;
    return float4(float3(0.07, 0.15, 0.09) * a, a);
}
"""

// MARK: - Geometrie

struct GPUBulb {
    var pos: SIMD2<Float>
    var angle: Float
    var size: Float
    var color: SIMD4<Float>   // rgb + Helligkeit
    var style: Float
}

/// Baut Kabel und Birnen für einen Bildschirm und berechnet pro Frame die Helligkeit.
final class LightString {
    struct Anchor {
        var pos: SIMD2<Float>
        var angle: Float
        var phase: Float
        var freq: Float
    }

    private(set) var anchors: [Anchor] = []
    private(set) var wire: [SIMD2<Float>] = []   // Dreiecke (je 3 Punkte)
    private var key = ""

    /// rect: Bereich in lokalen Koordinaten, an dessen Rand die Kette hängt (oben = maxY).
    func layout(rect: CGRect, around: Bool, style: BulbStyle, size: Float) {
        let k = "\(rect)|\(around)|\(style.rawValue)|\(size)"
        guard k != key else { return }
        key = k
        anchors = []
        wire = []

        let fairy = style == .fairy
        let span: Float = (fairy ? 80 : 120) * size
        let sag: Float = (fairy ? 9 : 15) * size
        let bulbGap: Float = (fairy ? 16 : (style == .mini ? 30 : 44)) * size

        let x0 = Float(rect.minX) + 2, x1 = Float(rect.maxX) - 2
        let y0 = Float(rect.minY) + 2, y1 = Float(rect.maxY) - 1
        // Segmente: Start, Ende, Richtung nach innen
        var segs: [(SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)] = [(SIMD2(x0, y1), SIMD2(x1, y1), SIMD2(0, -1))]
        if around {
            segs.append((SIMD2(x1, y1), SIMD2(x1, y0), SIMD2(-1, 0)))
            segs.append((SIMD2(x1, y0), SIMD2(x0, y0), SIMD2(0, 1)))
            segs.append((SIMD2(x0, y0), SIMD2(x0, y1), SIMD2(1, 0)))
        }

        var index = 0
        for (a, b, inward) in segs {
            let len = simd_length(b - a)
            let dir = (b - a) / len
            let spans = max(1, Int((len / span).rounded()))
            let sl = len / Float(spans)
            let perSpan = max(1, Int((sl / bulbGap).rounded()))
            for sIdx in 0..<spans {
                let s0 = Float(sIdx) * sl
                // Kabel: Parabel zwischen zwei Haken, durchhängend nach innen
                var prev: SIMD2<Float>?
                let steps = max(6, Int(sl / 6))
                for st in 0...steps {
                    let u = Float(st) / Float(steps)
                    let p = a + dir * (s0 + u * sl) + inward * (4 * sag * u * (1 - u))
                    if let q = prev { addLine(q, p, width: fairy ? 1.0 : 1.6) }
                    prev = p
                }
                for k in 0..<perSpan {
                    let u = (Float(k) + 0.5) / Float(perSpan)
                    let p = a + dir * (s0 + u * sl) + inward * (4 * sag * u * (1 - u))
                    // Birne zeigt nach innen, leicht schräg entlang des Kabels
                    let slope = 4 * sag * (1 - 2 * u) / sl
                    let base = atan2f(inward.x, -inward.y)
                    var angle = base + slope * 0.6 * (inward.y < 0 ? 1 : -1)
                    if around && inward.y == 0 { angle = base }
                    let seed = Float(index)
                    anchors.append(Anchor(pos: p, angle: angle,
                                          phase: fract(sinf(seed * 12.9898) * 43758.547) * 6.283,
                                          freq: 0.6 + fract(sinf(seed * 78.233) * 9631.17) * 1.6))
                    index += 1
                }
            }
        }
    }

    private func addLine(_ p: SIMD2<Float>, _ q: SIMD2<Float>, width: Float) {
        let d = q - p
        let l = simd_length(d)
        guard l > 0.01 else { return }
        let n = SIMD2(-d.y, d.x) / l * (width * 0.5)
        wire += [p + n, p - n, q + n, p - n, q - n, q + n]
    }

    /// Helligkeit 0…1 einer Birne zum Zeitpunkt t.
    func brightness(_ i: Int, t: Float, pattern: LightPattern) -> Float {
        let a = anchors[i]
        let n = Float(anchors.count)
        switch pattern {
        case .twinkle:
            let s = 0.5 + 0.5 * sinf(t * a.freq * 1.6 + a.phase)
            return 0.35 + 0.65 * s * s * (3 - 2 * s)
        case .chase:
            let pos = t * 5
            let k = (Float(i) - pos).truncatingRemainder(dividingBy: 3)
            let m = k < 0 ? k + 3 : k
            return m < 1 ? 1 : 0.2
        case .wave:
            return 0.25 + 0.75 * (0.5 + 0.5 * sinf(Float(i) * 0.45 - t * 2.6))
        case .meteor:
            let head = (t * 14).truncatingRemainder(dividingBy: n + 14)
            let d = head - Float(i)
            return d >= 0 && d < 12 ? max(0.18, expf(-d * 0.32)) : 0.18
        case .steady:
            return 0.85 + 0.15 * sinf(t * 0.8 + Float(i) * 0.3)
        }
    }

    func bulbs(t: Float, settings: Settings, size: Float) -> [GPUBulb] {
        let palette = settings.lightColors.palette
        let style = settings.bulbStyle
        let w: Float
        switch style {
        case .classic: w = 13
        case .globe: w = 15
        case .mini: w = 8
        case .fairy: w = 6
        case .pixel: w = 12
        }
        return anchors.indices.map { i in
            let c = palette[i % palette.count]
            let b = brightness(i, t: t, pattern: settings.lightPattern)
            let sway = sinf(t * 1.3 + anchors[i].phase) * 0.04
            return GPUBulb(pos: anchors[i].pos, angle: anchors[i].angle + sway, size: w * size,
                           color: SIMD4(c.x, c.y, c.z, b), style: Float(style.rawValue))
        }
    }
}

private func fract(_ x: Float) -> Float { x - floorf(x) }
