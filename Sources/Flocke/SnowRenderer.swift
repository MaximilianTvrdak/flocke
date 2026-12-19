import AppKit
import MetalKit
import QuartzCore
import simd

// MARK: - Metal-Grundlagen (einmal pro App)

private let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Flake { float2 pos; float size; float alpha; };
struct Uniforms { float2 viewSize; float pixelMode; float pixelSize; };
struct VOut { float4 position [[position]]; float2 uv; float alpha; float pixel; float seed; };

vertex VOut snowVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                       const device Flake *flakes [[buffer(0)]],
                       constant Uniforms &u [[buffer(1)]]) {
    const float2 corners[4] = { float2(-1,-1), float2(1,-1), float2(-1,1), float2(1,1) };
    Flake f = flakes[iid];
    float2 c = corners[vid];
    float2 world;
    if (u.pixelMode > 0.5) {
        float2 base = floor(f.pos / u.pixelSize) * u.pixelSize;
        world = base + (c * 0.5 + 0.5) * f.size;
    } else {
        world = f.pos + c * (f.size * 0.5);
    }
    VOut o;
    o.position = float4(world / u.viewSize * 2.0 - 1.0, 0.0, 1.0);
    o.uv = c;
    o.alpha = f.alpha;
    o.pixel = u.pixelMode;
    o.seed = float(iid % 997u);
    return o;
}

fragment float4 snowFragment(VOut in [[stage_in]]) {
    float a = in.alpha;
    if (in.pixel > 1.5) {
        // Block-Schnee: 4×4 Texel, leicht unterschiedliche Weißtöne, unten/rechts schattiert
        float2 cell = min(floor((in.uv * 0.5 + 0.5) * 4.0), float2(3.0));
        float n = fract(sin(dot(cell + in.seed * 0.37, float2(12.9898, 78.233))) * 43758.5453);
        float3 col = mix(float3(0.84, 0.9, 0.97), float3(1.0, 1.0, 1.0), step(0.35, n) * 0.6 + step(0.75, n) * 0.4);
        if (cell.y < 0.5 || cell.x > 2.5) col *= 0.82;
        else if (cell.y > 2.5 || cell.x < 0.5) col = min(col * 1.06, float3(1.0));
        return float4(col * a, a);
    }
    if (in.pixel < 0.5) {
        a *= 1.0 - smoothstep(0.3, 1.0, length(in.uv));
    }
    if (a < 0.002) discard_fragment();
    return float4(float3(0.97, 0.985, 1.0) * a, a);
}

struct PileVertex { float2 pos; float shade; float alpha; };
struct POut { float4 position [[position]]; float shade; float alpha; };

vertex POut pileVertex(uint vid [[vertex_id]],
                       const device PileVertex *v [[buffer(0)]],
                       constant Uniforms &u [[buffer(1)]]) {
    POut o;
    o.position = float4(v[vid].pos / u.viewSize * 2.0 - 1.0, 0.0, 1.0);
    o.shade = v[vid].shade;
    o.alpha = v[vid].alpha;
    return o;
}

fragment float4 pileFragment(POut in [[stage_in]]) {
    float s = clamp(in.shade, 0.0, 1.0);
    float3 under = float3(0.74, 0.81, 0.93);
    float3 col = mix(under, float3(1.0), smoothstep(0.0, 0.8, s));
    float a = 0.9 * clamp(in.alpha, 0.0, 1.0);
    return float4(col * a, a);
}
"""

final class MetalContext {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let snowPipeline: MTLRenderPipelineState
    let pilePipeline: MTLRenderPipelineState
    let bulbPipeline: MTLRenderPipelineState
    let glowPipeline: MTLRenderPipelineState
    let wirePipeline: MTLRenderPipelineState
    let sampleCount = 4

    init() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            fatalError("Metal nicht verfügbar")
        }
        self.device = device
        self.queue = queue
        do {
            let lib = try device.makeLibrary(source: shaderSource + lightsShaderSource, options: nil)
            let samples = 4
            func pipeline(_ v: String, _ f: String, additive: Bool = false) throws -> MTLRenderPipelineState {
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = lib.makeFunction(name: v)
                desc.fragmentFunction = lib.makeFunction(name: f)
                desc.rasterSampleCount = samples
                let ca = desc.colorAttachments[0]!
                ca.pixelFormat = .bgra8Unorm
                ca.isBlendingEnabled = true
                ca.sourceRGBBlendFactor = .one
                ca.destinationRGBBlendFactor = additive ? .one : .oneMinusSourceAlpha
                ca.sourceAlphaBlendFactor = .one
                ca.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return try device.makeRenderPipelineState(descriptor: desc)
            }
            snowPipeline = try pipeline("snowVertex", "snowFragment")
            pilePipeline = try pipeline("pileVertex", "pileFragment")
            bulbPipeline = try pipeline("bulbVertex", "bulbFragment")
            glowPipeline = try pipeline("glowVertex", "glowFragment", additive: true)
            wirePipeline = try pipeline("wireVertex", "wireFragment")
        } catch {
            fatalError("Shader-Fehler: \(error)")
        }
    }
}

// MARK: - Datentypen

private struct GPUFlake {
    var pos: SIMD2<Float>
    var size: Float
    var alpha: Float
}

private struct PileVertex {
    var pos: SIMD2<Float>
    var shade: Float
    var alpha: Float = 1
}

private struct Uniforms {
    var viewSize: SIMD2<Float>
    var pixelMode: Float
    var pixelSize: Float
}

private struct Flake {
    var pos: SIMD2<Float>
    var vel: SIMD2<Float>
    var depth: Float   // 0 = weit weg (klein, langsam, blass) … 1 = nah
    var phase: Float
    var sway: Float
    /// Restlebensdauer in s für lose Schneereste (−1 = normale Flocke)
    var life: Float = -1
}

// MARK: - Renderer + Simulation (ein Bildschirm)

final class SnowRenderer: NSObject, MTKViewDelegate {
    private let ctx: MetalContext
    private let settings = Settings.shared
    private let world = PileWorld.shared

    private var flakes: [Flake] = []
    private var debris: [Flake] = []
    private var flakeBuffers: [MTLBuffer] = []
    private var pileBuffers: [MTLBuffer?] = [nil, nil, nil]
    private var bulbBuffers: [MTLBuffer?] = [nil, nil, nil]
    private var wireBuffers: [MTLBuffer?] = [nil, nil, nil]
    private let lights = LightString()
    private var bufferIndex = 0
    private var capacity = 0
    private let inflight = DispatchSemaphore(value: 3)

    private var size = SIMD2<Float>(0, 0)
    private var origin = SIMD2<Double>(0, 0)   // globale Position des Overlays
    private var lastTime: CFTimeInterval = 0
    private var time: Float = 0
    private var seeded = false

    private var lastMouse: SIMD2<Float>?
    private var mouseVel = SIMD2<Float>(0, 0)

    private let pixelSize: Float = 2
    private let blowRadius: Float = 110
    /// Flocken unter dieser Tiefe sind „hinten“: fliegen hinter Text/Eingabefeldern, landen nicht
    private let backDepth: Float = 0.6
    /// Ab dieser Tiefe landen Flocken auf Haufen
    private let landDepth: Float = 0.42
    private let maxDebris = 1500

    init(context: MetalContext) {
        ctx = context
        super.init()
    }

    func resetClock() {
        lastTime = 0
        lastMouse = nil
    }

    var hasFlakes: Bool { !flakes.isEmpty || !debris.isEmpty }

    func mtkView(_ view: MTKView, drawableSizeWillChange _: CGSize) {
        updateSize(view)
    }

    private func updateSize(_ view: MTKView) {
        if let f = view.window?.frame { origin = SIMD2(Double(f.minX), Double(f.minY)) }
        let b = view.bounds.size
        let newSize = SIMD2(Float(b.width), Float(b.height))
        guard newSize != size, newSize.x > 0, newSize.y > 0 else { return }
        size = newSize
        for i in flakes.indices {
            flakes[i].pos.x = flakes[i].pos.x.truncatingRemainder(dividingBy: size.x)
            if flakes[i].pos.y > size.y { flakes[i].pos.y = Float.random(in: 0..<size.y) }
        }
        let needed = max(64, Int(Double(size.x * size.y) / 1_000_000 * Intensity.blizzard.density * 1.3))
        if needed > capacity {
            capacity = needed
            flakeBuffers = (0..<3).map { _ in
                ctx.device.makeBuffer(length: MemoryLayout<GPUFlake>.stride * (capacity + maxDebris), options: .storageModeShared)!
            }
        }
    }

    private var targetCount: Int {
        guard settings.snowEnabled else { return 0 }
        return min(capacity, Int(Double(size.x * size.y) / 1_000_000 * settings.intensity.density))
    }

    private func fallSpeed(_ depth: Float) -> Float {
        (22 + 58 * depth) * Float(settings.speed)
    }

    private func makeFlake(anywhere: Bool) -> Flake {
        let depth = powf(Float.random(in: 0...1), 1.6)
        let y = anywhere ? Float.random(in: 0..<size.y) : size.y + Float.random(in: 4...40)
        return Flake(pos: SIMD2(Float.random(in: 0..<size.x), y),
                     vel: SIMD2(0, -fallSpeed(depth)),
                     depth: depth,
                     phase: Float.random(in: 0..<(2 * .pi)),
                     sway: Float.random(in: 0.4...1.3))
    }

    // MARK: Simulation

    /// Prüft, ob eine Flocke auf einem Haufen landet; wenn ja, wird Schnee aufgetragen.
    private func land(_ prev: SIMD2<Float>, _ cur: SIMD2<Float>, depth: Float) -> Bool {
        guard settings.pilesEnabled else { return false }
        let gx = Double(cur.x) + origin.x
        guard let list = world.bins[Int(floor(gx / 64))] else { return false }
        let gyPrev = Double(prev.y) + origin.y, gy = Double(cur.y) + origin.y
        for p in list where gx >= p.x0 && gx < p.x0 + p.width {
            let top = p.y + Double(p.height(at: gx))
            if gyPrev >= top - 0.5, gy < top, p.isVisible(gx) {
                p.deposit(at: gx, amount: 2.5 + 4.0 * depth)
                return true
            }
        }
        return false
    }

    private func step(_ f: inout Flake, dt: Float, wind: Float, mouse: SIMD2<Float>?, mouseSpeed: Float) {
        let targetVel = SIMD2(wind * (0.45 + 0.8 * f.depth) + sinf(time * f.sway + f.phase) * (6 + 12 * f.depth),
                              -fallSpeed(f.depth))
        f.vel += (targetVel - f.vel) * min(1, dt * 1.8)

        if let mouse {
            let d = f.pos - mouse
            let dist2 = simd_length_squared(d)
            if dist2 < blowRadius * blowRadius {
                let dist = sqrtf(dist2)
                let s = 1 - dist / blowRadius
                let s2 = s * s
                let dir = dist > 0.01 ? d / dist : SIMD2(0, 1)
                let push = (50 + mouseSpeed * 0.9) * s2 * 10
                f.vel += (dir * push + mouseVel * s2 * 2.5) * dt
                let v = length(f.vel)
                if v > 1500 { f.vel *= 1500 / v }
            }
        }
        f.pos += f.vel * dt
        if f.pos.x < -20 { f.pos.x += size.x + 40 } else if f.pos.x > size.x + 20 { f.pos.x -= size.x + 40 }
        if f.pos.y > size.y + 200 { f.pos.y = size.y + 200; f.vel.y = min(f.vel.y, 0) }
    }

    private func update(dt: Float, window: NSWindow?) {
        let target = targetCount
        if !seeded, target > 0 {
            flakes = (0..<target).map { _ in makeFlake(anywhere: true) }
            seeded = true
        }
        if flakes.count < target {
            let add = min(target - flakes.count, max(1, Int(Float(target) * dt / 3)))
            for _ in 0..<add { flakes.append(makeFlake(anywhere: false)) }
        }

        // Lose Flocken aus abgeschüttelten Haufen übernehmen
        if let frame = window?.frame {
            for d in world.takeDebris(in: frame) where debris.count < maxDebris {
                let local = SIMD2(Float(d.pos.x - origin.x), Float(d.pos.y - origin.y))
                debris.append(Flake(pos: local, vel: d.vel, depth: Float.random(in: 0.5...0.9),
                                    phase: Float.random(in: 0..<(2 * .pi)), sway: Float.random(in: 0.4...1.3),
                                    life: Float.random(in: 0.5...1.1)))
            }
        }

        let base = Float(settings.wind) * 75
        let gust = 1 + 0.35 * sinf(time * 0.13) + 0.2 * sinf(time * 0.41 + 1.3)
        // Sturmböen: alle ~40 s ein kurzer, heftiger Stoß (sechste Potenz = spitze Welle)
        let storm = settings.gusts ? powf(max(0, sinf(time * 0.08)), 6) * 90 : 0
        let wind = base * gust + 4 * sinf(time * 0.07) + storm

        var mouse: SIMD2<Float>?
        if settings.mouseBlow, let window {
            let m = NSEvent.mouseLocation
            let local = SIMD2(Float(m.x - window.frame.minX), Float(m.y - window.frame.minY))
            if let last = lastMouse, dt > 0 { mouseVel = mix(mouseVel, (local - last) / dt, t: 0.35) }
            lastMouse = local
            let r = blowRadius
            if local.x > -r, local.y > -r, local.x < size.x + r, local.y < size.y + r { mouse = local }
        } else {
            lastMouse = nil
            mouseVel = .zero
        }
        let mouseSpeed = min(length(mouseVel), 3000)

        var excess = flakes.count - target
        var i = 0
        while i < flakes.count {
            var f = flakes[i]
            let prev = f.pos
            step(&f, dt: dt, wind: wind, mouse: mouse, mouseSpeed: mouseSpeed)
            var recycle = f.pos.y < -10
            if !recycle, f.depth >= landDepth, f.vel.y < 0, land(prev, f.pos, depth: f.depth) { recycle = true }
            if recycle {
                if excess > 0 {
                    flakes.swapAt(i, flakes.count - 1)
                    flakes.removeLast()
                    excess -= 1
                    continue
                }
                f = makeFlake(anywhere: false)
            }
            flakes[i] = f
            i += 1
        }

        i = 0
        while i < debris.count {
            var f = debris[i]
            let prev = f.pos
            step(&f, dt: dt, wind: wind, mouse: mouse, mouseSpeed: mouseSpeed)
            _ = prev
            f.life -= dt
            // Lose Reste stäuben weg und landen nicht neu → Wischen macht den Schnee wirklich weniger
            if f.pos.y < -10 || f.life <= 0 {
                debris.swapAt(i, debris.count - 1)
                debris.removeLast()
                continue
            }
            debris[i] = f
            i += 1
        }
    }

    // MARK: GPU-Daten

    /// 0 = ganz verdeckt, 1 = frei. Ferne Flocken verschwinden weich hinter Text/Eingabefeldern.
    private func occlusion(_ pos: SIMD2<Float>, radius: Float) -> Float {
        let gx = Double(pos.x) + origin.x, gy = Double(pos.y) + origin.y
        guard let rects = world.occluderRows[Int(floor(gy / 64))] else { return 1 }
        var factor: Float = 1
        let s = Double(max(radius, 1))
        for r in rects where gx > r.minX - s && gx < r.maxX + s && gy > r.minY - s && gy < r.maxY + s {
            let d = min(gx - r.minX, r.maxX - gx, gy - r.minY, r.maxY - gy)   // >0 = innen
            factor = min(factor, Float(min(1, max(0, (s - d) / (2 * s)))))
            if factor == 0 { break }
        }
        return factor
    }

    private func writeFlakes(into buffer: MTLBuffer) -> Int {
        let ptr = buffer.contents().bindMemory(to: GPUFlake.self, capacity: capacity + maxDebris)
        let pixel = settings.style != .modern
        let blocks = settings.style == .blocks
        let useOcclusion = !world.occluderRows.isEmpty
        var n = 0
        func put(_ f: Flake) {
            var size: Float, alpha: Float
            if blocks {
                size = f.depth > 0.7 ? 8 : (f.depth > 0.4 ? 6 : 4)
                alpha = 0.7 + 0.3 * f.depth
            } else if pixel {
                size = f.depth > 0.6 ? pixelSize * 2 : pixelSize
                alpha = 0.75 + 0.25 * f.depth
            } else {
                size = 1.6 + 4.6 * f.depth
                alpha = 0.35 + 0.6 * f.depth
            }
            size *= Float(max(0.5, settings.flakeScale))
            if f.life >= 0 { alpha *= min(1, f.life / 0.5) }
            if useOcclusion, f.depth < backDepth {
                var o = occlusion(f.pos, radius: size * 0.5)
                if pixel { o = o < 0.5 ? 0 : 1 }
                alpha *= o
                if alpha < 0.01 { return }
            }
            ptr[n] = GPUFlake(pos: f.pos, size: size, alpha: alpha)
            n += 1
        }
        for f in flakes.prefix(capacity) { put(f) }
        for f in debris.prefix(maxDebris) { put(f) }
        return n
    }

    private func buildPileVertices() -> [PileVertex] {
        guard settings.pilesEnabled else { return [] }
        let fx0 = origin.x, fx1 = origin.x + Double(size.x)
        let fy0 = origin.y, fy1 = origin.y + Double(size.y)
        let pixel = settings.style != .modern
        let step: Float = settings.style == .blocks ? 3 : 2
        var v: [PileVertex] = []
        v.reserveCapacity(4096)
        for p in world.piles where p.active && !p.visible.isEmpty && p.y >= fy0 - 1 && p.y <= fy1 {
            let n = p.heights.count
            let h = p.heights
            let baseY = Float(p.y - fy0)
            for iv in p.visible {
                let lo = max(iv.lowerBound, fx0), hi = min(iv.upperBound, fx1)
                guard hi - lo > 1 else { continue }
                let i0 = max(0, Int((lo - p.x0) / Pile.cell)), i1 = min(n - 1, Int((hi - p.x0) / Pile.cell))
                guard i1 >= i0 else { continue }
                for i in i0...i1 {
                    var xa = p.x0 + Double(i) * Pile.cell, xb = xa + Pile.cell
                    xa = max(xa, lo); xb = min(xb, hi)
                    guard xb > xa else { continue }
                    var ha: Float, hb: Float
                    if pixel {
                        ha = floor(h[i] / step) * step; hb = ha
                    } else {
                        ha = (h[max(0, i - 1)] + h[i]) * 0.5
                        hb = (h[i] + h[min(n - 1, i + 1)]) * 0.5
                    }
                    if ha < 0.05 && hb < 0.05 { continue }
                    let fa = min(1, ha / 2.5), fb = min(1, hb / 2.5)   // dünner Schnee blendet weich ein
                    let ax = Float(xa - fx0), bx = Float(xb - fx0)
                    let bottom = baseY - 0.5
                    let a0 = PileVertex(pos: SIMD2(ax, bottom), shade: 0.3, alpha: fa)
                    let b0 = PileVertex(pos: SIMD2(bx, bottom), shade: 0.3, alpha: fb)
                    let a1 = PileVertex(pos: SIMD2(ax, baseY + ha), shade: 1, alpha: fa)
                    let b1 = PileVertex(pos: SIMD2(bx, baseY + hb), shade: 1, alpha: fb)
                    v.append(a0); v.append(b0); v.append(a1)
                    v.append(b0); v.append(b1); v.append(a1)
                }
            }
        }
        return v
    }

    /// Kopiert ein Array in den Puffer des aktuellen Slots (wächst bei Bedarf).
    private func upload<T>(_ items: [T], into buffers: inout [MTLBuffer?], slot: Int) -> MTLBuffer? {
        guard !items.isEmpty else { return nil }
        let len = MemoryLayout<T>.stride * items.count
        if buffers[slot] == nil || buffers[slot]!.length < len {
            buffers[slot] = ctx.device.makeBuffer(length: max(len, 16 * 1024) * 2, options: .storageModeShared)
        }
        items.withUnsafeBytes { buffers[slot]?.contents().copyMemory(from: $0.baseAddress!, byteCount: len) }
        return buffers[slot]
    }

    // MARK: Zeichnen

    func draw(in view: MTKView) {
        updateSize(view)
        guard capacity > 0 else { return }

        let now = CACurrentMediaTime()
        let dt = lastTime == 0 ? Float(1.0 / 60) : min(Float(now - lastTime), 1.0 / 20)
        lastTime = now
        time += dt
        world.tick(now: now)
        update(dt: dt, window: view.window)

        inflight.wait()
        let slot = bufferIndex
        bufferIndex = (bufferIndex + 1) % 3
        let flakeBuffer = flakeBuffers[slot]
        let count = writeFlakes(into: flakeBuffer)

        let verts = buildPileVertices()
        var pileBuffer: MTLBuffer?
        if !verts.isEmpty {
            let len = MemoryLayout<PileVertex>.stride * verts.count
            if let b = pileBuffers[slot], b.length >= len {
                pileBuffer = b
            } else {
                pileBuffer = ctx.device.makeBuffer(length: max(len, 64 * 1024) * 2, options: .storageModeShared)
                pileBuffers[slot] = pileBuffer
            }
            verts.withUnsafeBytes { pileBuffer?.contents().copyMemory(from: $0.baseAddress!, byteCount: len) }
        }

        // Lichterkette
        var bulbs: [GPUBulb] = []
        var wireVerts: [PileVertex] = []
        if settings.lightsEnabled, let screen = view.window?.screen {
            let vf = screen.visibleFrame.offsetBy(dx: -CGFloat(origin.x), dy: -CGFloat(origin.y))
            // Kleine Bildschirme bekommen proportional kleinere Birnen
            let bulbSize = Float(settings.bulbSize) * min(1, max(0.7, size.x / 1512))
            lights.layout(rect: vf, around: settings.lightsAround, style: settings.bulbStyle, size: bulbSize)
            bulbs = lights.bulbs(t: time * Float(max(0.2, settings.lightSpeed)), settings: settings, size: bulbSize)
            wireVerts = lights.wire.map { PileVertex(pos: $0, shade: 0, alpha: 1) }
        }
        let bulbBuffer = upload(bulbs, into: &bulbBuffers, slot: slot)
        let wireBuffer = upload(wireVerts, into: &wireBuffers, slot: slot)

        guard let rpd = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cb = ctx.queue.makeCommandBuffer(),
              let enc = cb.makeRenderCommandEncoder(descriptor: rpd)
        else {
            inflight.signal()
            return
        }
        cb.addCompletedHandler { [inflight] _ in inflight.signal() }

        var u = Uniforms(viewSize: size, pixelMode: Float(settings.style.rawValue), pixelSize: pixelSize)
        if let pileBuffer {
            enc.setRenderPipelineState(ctx.pilePipeline)
            enc.setVertexBuffer(pileBuffer, offset: 0, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: verts.count)
        }
        if count > 0 {
            enc.setRenderPipelineState(ctx.snowPipeline)
            enc.setVertexBuffer(flakeBuffer, offset: 0, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        if let wireBuffer {
            enc.setRenderPipelineState(ctx.wirePipeline)
            enc.setVertexBuffer(wireBuffer, offset: 0, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: wireVerts.count)
        }
        if let bulbBuffer {
            enc.setVertexBuffer(bulbBuffer, offset: 0, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.setRenderPipelineState(ctx.glowPipeline)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: bulbs.count)
            enc.setRenderPipelineState(ctx.bulbPipeline)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: bulbs.count)
        }
        enc.endEncoding()
        cb.present(drawable)
        cb.commit()
    }
}
