import AppKit
import CoreGraphics
import QuartzCore

// Alle Koordinaten hier: global, Cocoa (Ursprung unten links am Hauptbildschirm), in Punkten.

struct WinInfo {
    let id: CGWindowID
    let pid: pid_t
    let rect: CGRect
    let layer: Int
    let z: Int          // 0 = vorderstes Fenster
}

enum SurfaceKind { case ground, dock, windowTop, element }

/// Kante aus dem Accessibility-Scan, relativ zum Fenster (dx von links, dTop von oben nach unten).
struct RelEdge {
    var dx: Double
    var dTop: Double
    var width: Double
    var maxHeight: Float
}

/// Rechteck (Text, Eingabefeld), hinter dem ferne Flocken verschwinden; relativ zum Fenster.
struct RelRect {
    var dx: Double
    var dTop: Double
    var width: Double
    var height: Double
}

struct Debris {
    var pos: SIMD2<Double>
    var vel: SIMD2<Float>
}

final class Pile {
    static let cell: Double = 3

    let kind: SurfaceKind
    var windowID: CGWindowID
    var x0: Double
    var y: Double
    var width: Double
    var maxHeight: Float
    var heights: [Float]
    var visible: [ClosedRange<Double>] = []
    var active = true
    var z = Int.max
    var relX = 0.0, relTop = 0.0   // nur .element
    var spill: Float = 0

    init(kind: SurfaceKind, windowID: CGWindowID = 0, x0: Double, y: Double, width: Double, maxHeight: Float) {
        self.kind = kind
        self.windowID = windowID
        self.x0 = x0
        self.y = y
        self.width = width
        self.maxHeight = maxHeight
        heights = Array(repeating: 0, count: max(2, Int(ceil(width / Pile.cell))))
    }

    func resize(_ newWidth: Double) {
        guard abs(newWidth - width) > 0.5 else { return }
        let n = max(2, Int(ceil(newWidth / Pile.cell)))
        if n != heights.count {
            let old = heights
            heights = (0..<n).map { i in
                let src = Double(i) / Double(max(1, n - 1)) * Double(old.count - 1)
                let a = Int(src), b = min(old.count - 1, a + 1)
                let t = Float(src - Double(a))
                return old[a] * (1 - t) + old[b] * t
            }
        }
        width = newWidth
    }

    @inline(__always) func index(_ gx: Double) -> Int? {
        let i = Int((gx - x0) / Pile.cell)
        return i >= 0 && i < heights.count ? i : nil
    }

    func height(at gx: Double) -> Float {
        guard let i = index(gx) else { return 0 }
        return heights[i]
    }

    func isVisible(_ gx: Double) -> Bool {
        visible.contains { $0.contains(gx) }
    }

    private static let kernel: [Float] = [0.08, 0.2, 0.44, 0.2, 0.08]

    func deposit(at gx: Double, amount: Float) {
        guard let i = index(gx) else { return }
        let a = amount * Float.random(in: 0.5...1.5)   // ungleichmäßig → natürliche Hügel
        for k in -2...2 {
            let j = i + k
            if j >= 0 && j < heights.count { heights[j] += a * Pile.kernel[k + 2] }
        }
    }

    var total: Float { heights.reduce(0, +) }
}

/// Verwaltet alle Schneehaufen, Fensterbewegungen und Verdeckungen. Läuft auf dem Main-Thread.
final class PileWorld {
    static let shared = PileWorld()
    private let settings = Settings.shared
    private let ownPID = getpid()

    private(set) var windows: [WinInfo] = []
    private(set) var piles: [Pile] = []
    /// Haufen, gruppiert nach 64-pt-Spalten (für schnelle Kollision)
    private(set) var bins: [Int: [Pile]] = [:]
    /// Verdeckende Rechtecke (Text/Eingabefelder) in globalen Koordinaten, gruppiert nach 64-pt-Zeilen
    private(set) var occluderRows: [Int: [CGRect]] = [:]

    private var grounds: [CGDirectDisplayID: Pile] = [:]
    private var dock: Pile?
    private var windowTops: [CGWindowID: Pile] = [:]
    private var elements: [CGWindowID: [Pile]] = [:]
    private var occluders: [CGWindowID: [RelRect]] = [:]
    private var motion: [CGWindowID: Motion] = [:]
    private var dormantSince: [CGWindowID: CFTimeInterval] = [:]

    private var screens: [(id: CGDirectDisplayID, frame: CGRect, top: Double)] = []
    private var lastTick: CFTimeInterval = 0
    private var lastPoll: CFTimeInterval = 0
    private var lastShakeRequest = 0
    private(set) var pendingDebris: [Debris] = []

    private var lastMouse: CGPoint?
    private var mouseVel = CGVector.zero

    /// Maus streicht durch einen Haufen → Schnee wird weggeschoben.
    private func sweep(dt: Double) {
        let m = NSEvent.mouseLocation
        defer { lastMouse = m }
        guard let l = lastMouse, dt > 0 else { return }
        let raw = CGVector(dx: (m.x - l.x) / dt, dy: (m.y - l.y) / dt)
        mouseVel = CGVector(dx: mouseVel.dx * 0.5 + raw.dx * 0.5, dy: mouseVel.dy * 0.5 + raw.dy * 0.5)
        let speed = hypot(mouseVel.dx, mouseVel.dy)
        guard speed > 40, let list = bins[Int(floor(m.x / 64))] else { return }
        let radius = 24.0
        let strength = Float(min(1, speed / 600) * min(1, dt * 14))
        for p in list where p.isVisible(m.x) {
            let h = Double(p.height(at: m.x))
            guard h > 0.5, m.y >= p.y - 8, m.y <= p.y + h + 16 else { continue }
            var removed: Float = 0
            let i0 = max(0, Int((m.x - radius - p.x0) / Pile.cell)), i1 = min(p.heights.count - 1, Int((m.x + radius - p.x0) / Pile.cell))
            guard i1 >= i0 else { continue }
            for i in i0...i1 {
                let cx = p.x0 + (Double(i) + 0.5) * Pile.cell
                let d = abs(cx - m.x) / radius
                guard d < 1 else { continue }
                let r = p.heights[i] * strength * Float(1 - d * d)
                p.heights[i] -= r
                removed += r
            }
            let v = SIMD2(Float(mouseVel.dx), Float(mouseVel.dy)) * 0.6
            for _ in 0..<min(12, Int(removed / 3)) {
                let pos = SIMD2(m.x + Double.random(in: -radius...radius), p.y + Double.random(in: 0...max(1, h)))
                pendingDebris.append(Debris(pos: pos, vel: v + SIMD2(Float.random(in: -30...30), Float.random(in: 20...80))))
            }
        }
    }

    private struct Motion {
        var pos: CGPoint
        var vel = CGVector.zero
        var lastSign = 0
        var reversals: [CFTimeInterval] = []
    }

    // MARK: Takt

    /// Einmal pro Frame aufrufen (mehrere Bildschirme → nur der erste Aufruf zählt).
    func tick(now: CFTimeInterval) {
        guard now - lastTick > 0.004 else { return }
        let dt = lastTick == 0 ? 1.0 / 60 : min(now - lastTick, 0.05)
        lastTick = now

        if settings.shakeAllRequest != lastShakeRequest {
            lastShakeRequest = settings.shakeAllRequest
            for p in piles where p.kind != .ground { shed(p, fraction: 1, vel: SIMD2(0, 60)) }
            for p in piles where p.kind == .ground { shed(p, fraction: 1, vel: SIMD2(0, 260)) }
        }

        if !settings.pilesEnabled {
            if !piles.isEmpty { piles.forEach { drop($0) }; resetAll() }
            occluderRows = [:]
            return
        }
        if now - lastPoll >= 1.0 / 30 {
            poll(now: now, dt: lastPoll == 0 ? 1.0 / 30 : now - lastPoll)
            lastPoll = now
        }
        if settings.mouseBlow { sweep(dt: dt) } else { lastMouse = nil }
        simulate(dt: Float(dt))
    }

    var isEmpty: Bool { piles.allSatisfy { $0.total < 0.5 } && pendingDebris.isEmpty }

    func takeDebris(in frame: CGRect) -> [Debris] {
        guard !pendingDebris.isEmpty else { return [] }
        var taken: [Debris] = []
        pendingDebris.removeAll { d in
            if frame.contains(CGPoint(x: d.pos.x, y: d.pos.y)) { taken.append(d); return true }
            return false
        }
        // Teile, die auf keinem Bildschirm liegen, verwerfen
        pendingDebris.removeAll { d in !screens.contains { $0.frame.insetBy(dx: -50, dy: -50).contains(CGPoint(x: d.pos.x, y: d.pos.y)) } }
        return taken
    }

    private func resetAll() {
        grounds = [:]; dock = nil; windowTops = [:]; elements = [:]; occluders = [:]
        motion = [:]; dormantSince = [:]; piles = []; bins = [:]
    }

    // MARK: Fenster abfragen

    private func refreshScreens() {
        screens = NSScreen.screens.compactMap { s in
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            return (id, s.frame, Double(s.visibleFrame.maxY))
        }
    }

    private func poll(now: CFTimeInterval, dt: Double) {
        refreshScreens()
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []

        var wins: [WinInfo] = []
        var dockRect: CGRect?
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let layer = w[kCGWindowLayer as String] as? Int,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: bd as CFDictionary) else { continue }
            let alpha = w[kCGWindowAlpha as String] as? Double ?? 1
            let owner = w[kCGWindowOwnerName as String] as? String ?? ""
            let rect = CGRect(x: b.minX, y: primaryH - b.maxY, width: b.width, height: b.height)
            if owner == "Dock" {
                if layer == 20, b.height < 200, b.height > 30 { dockRect = rect }
                continue
            }
            guard alpha > 0.05, layer >= 0, layer < 24, owner != "Window Server" else { continue }
            wins.append(WinInfo(id: CGWindowID(w[kCGWindowNumber as String] as? Int ?? 0), pid: pid, rect: rect, layer: layer, z: wins.count))
        }
        windows = wins

        // Boden pro Bildschirm
        for s in screens {
            if let g = grounds[s.id] {
                g.x0 = s.frame.minX; g.y = s.frame.minY; g.resize(s.frame.width)
            } else {
                grounds[s.id] = Pile(kind: .ground, x0: s.frame.minX, y: s.frame.minY, width: s.frame.width, maxHeight: 26)
            }
        }
        grounds = grounds.filter { k, _ in screens.contains { $0.id == k } }

        // Dock
        if let r = dockRect {
            if let dp = dock { dp.x0 = r.minX + 6; dp.y = r.maxY - 4; dp.resize(r.width - 12); dp.active = true }
            else { dock = Pile(kind: .dock, x0: r.minX + 6, y: r.maxY - 4, width: r.width - 12, maxHeight: 12) }
        } else if let dp = dock, dp.active {
            dp.active = false   // Dock ausgeblendet: Haufen merken
        }

        // Fensteroberkanten
        var seen = Set<CGWindowID>()
        for w in wins where w.layer == 0 && w.rect.width >= 80 && w.rect.height >= 60 {
            seen.insert(w.id)
            dormantSince[w.id] = nil
            trackMotion(w, now: now, dt: dt)
            if let p = windowTops[w.id] {
                p.x0 = w.rect.minX; p.y = w.rect.maxY; p.resize(w.rect.width); p.active = true; p.z = w.z
                p.maxHeight = windowTopHeight(w)
            } else if settings.windowPiles {
                let p = Pile(kind: .windowTop, windowID: w.id, x0: w.rect.minX, y: w.rect.maxY, width: w.rect.width, maxHeight: windowTopHeight(w))
                p.z = w.z
                windowTops[w.id] = p
            }
            for p in elements[w.id] ?? [] {
                p.x0 = w.rect.minX + p.relX; p.y = w.rect.maxY - p.relTop; p.active = true; p.z = w.z
            }
        }
        if !settings.windowPiles { windowTops.values.forEach { drop($0) }; windowTops = [:] }

        // Verschwundene Fenster: geschlossen → Schnee fällt; anderer Space/minimiert → ruhen lassen
        for id in Set(windowTops.keys).union(elements.keys) where !seen.contains(id) {
            if dormantSince[id] == nil {
                dormantSince[id] = now
                let exists = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.isEmpty == false
                if !exists { removeWindow(id, fall: true); continue }
                windowTops[id]?.active = false
                elements[id]?.forEach { $0.active = false }
            } else if now - dormantSince[id]! > 600 {
                removeWindow(id, fall: false)
            }
        }
        motion = motion.filter { seen.contains($0.key) }

        rebuild()
    }

    /// Normale Fenster: kleine Verwehung. Fenster direkt unter der Menüleiste: nur ein feiner Frostrand,
    /// damit die Menüleiste lesbar bleibt.
    private func windowTopHeight(_ w: WinInfo) -> Float {
        let underMenu = screens.contains { w.rect.maxY >= $0.top - 1 && w.rect.maxY <= $0.frame.maxY && w.rect.midX >= $0.frame.minX && w.rect.midX <= $0.frame.maxX }
        return underMenu ? 2.2 : 7
    }

    private func removeWindow(_ id: CGWindowID, fall: Bool) {
        if let p = windowTops.removeValue(forKey: id), fall { drop(p) }
        for p in elements.removeValue(forKey: id) ?? [] where fall { drop(p) }
        occluders[id] = nil
        dormantSince[id] = nil
    }

    private func trackMotion(_ w: WinInfo, now: CFTimeInterval, dt: Double) {
        let pos = w.rect.origin
        guard var m = motion[w.id] else { motion[w.id] = Motion(pos: pos); return }
        let raw = CGVector(dx: (pos.x - m.pos.x) / max(dt, 0.001), dy: (pos.y - m.pos.y) / max(dt, 0.001))
        m.vel = CGVector(dx: m.vel.dx * 0.4 + raw.dx * 0.6, dy: m.vel.dy * 0.4 + raw.dy * 0.6)
        m.pos = pos
        let speed = hypot(m.vel.dx, m.vel.dy)
        let v = SIMD2(Float(m.vel.dx), Float(m.vel.dy))

        // Schütteln: ≥3 Richtungswechsel in 0,9 s
        let sign = abs(raw.dx) > 250 ? (raw.dx > 0 ? 1 : -1) : 0
        if sign != 0 {
            if m.lastSign != 0, sign != m.lastSign { m.reversals.append(now) }
            m.lastSign = sign
        }
        m.reversals.removeAll { now - $0 > 0.9 }
        if m.reversals.count >= 3 {
            m.reversals.removeAll()
            if let p = windowTops[w.id] { shed(p, fraction: 1, vel: v * 0.5) }
            elements[w.id]?.forEach { shed($0, fraction: 1, vel: v * 0.5) }
        } else if speed > 1400 {
            // Schwung: ein Teil fliegt ab
            let f = Float(min(0.5, (speed - 1400) / 2500) * min(1, dt * 6))
            if let p = windowTops[w.id] { shed(p, fraction: f, vel: v * 0.55) }
            elements[w.id]?.forEach { shed($0, fraction: f, vel: v * 0.55) }
        }
        motion[w.id] = m
    }

    // MARK: Accessibility-Ergebnisse

    func applyScan(windowID: CGWindowID, edges: [RelEdge], rects: [RelRect]) {
        guard settings.pilesEnabled, let w = windows.first(where: { $0.id == windowID }) else { return }
        occluders[windowID] = rects
        var old = elements[windowID] ?? []
        var new: [Pile] = []
        for e in edges {
            if let i = old.firstIndex(where: { p in
                abs(p.relTop - e.dTop) < 500 && overlap(p.relX, p.relX + p.width, e.dx, e.dx + e.width) > 0.8 * min(p.width, e.width)
            }) {
                let p = old.remove(at: i)
                p.relX = e.dx; p.relTop = e.dTop; p.resize(e.width); p.maxHeight = e.maxHeight
                new.append(p)
            } else {
                let p = Pile(kind: .element, windowID: windowID, x0: w.rect.minX + e.dx, y: w.rect.maxY - e.dTop, width: e.width, maxHeight: e.maxHeight)
                p.relX = e.dx; p.relTop = e.dTop
                new.append(p)
            }
            let p = new[new.count - 1]
            p.x0 = w.rect.minX + p.relX; p.y = w.rect.maxY - p.relTop; p.z = w.z
        }
        old.forEach { drop($0) }
        elements[windowID] = new
        rebuild()
    }

    /// Fokussierte Eingabebox hat sich bewegt/vergrößert → passenden Haufen und Verdecker mitziehen.
    func moveFocused(windowID: CGWindowID, edge e: RelEdge, rect: RelRect) {
        guard let w = windows.first(where: { $0.id == windowID }) else { return }
        var changed = false
        if let p = elements[windowID]?.first(where: { overlap($0.relX, $0.relX + $0.width, e.dx, e.dx + e.width) > 0.8 * min($0.width, e.width) }),
           abs(p.relTop - e.dTop) > 0.5 || abs(p.width - e.width) > 0.5 {
            p.relX = e.dx; p.relTop = e.dTop; p.resize(e.width)
            p.x0 = w.rect.minX + p.relX; p.y = w.rect.maxY - p.relTop
            changed = true
        }
        if var rs = occluders[windowID],
           let i = rs.firstIndex(where: { overlap($0.dx, $0.dx + $0.width, rect.dx, rect.dx + rect.width) > 0.8 * min($0.width, rect.width)
               && abs(($0.dTop + $0.height) - (rect.dTop + rect.height)) < 30 }) {
            if abs(rs[i].dTop - rect.dTop) > 0.5 || abs(rs[i].height - rect.height) > 0.5 { rs[i] = rect; occluders[windowID] = rs; changed = true }
        }
        if changed { rebuild() }
    }

    func clearElements() {
        guard !elements.isEmpty || !occluders.isEmpty else { return }
        elements.values.flatMap { $0 }.forEach { drop($0) }
        elements = [:]
        occluders = [:]
        rebuild()
    }

    private func overlap(_ a0: Double, _ a1: Double, _ b0: Double, _ b1: Double) -> Double {
        max(0, min(a1, b1) - max(a0, b0))
    }

    // MARK: Sichtbarkeit

    private func rebuild() {
        var all: [Pile] = []
        if settings.groundPiles {
            all += grounds.values
            if let dock { all.append(dock) }
        } else {
            for g in Array(grounds.values) + [dock].compactMap({ $0 }) where g.total > 0.5 { drop(g) }
        }
        all += windowTops.values
        if !settings.behindWindows { all += elements.values.flatMap { $0 } }
        piles = all

        var b: [Int: [Pile]] = [:]
        for p in all {
            p.visible = p.active ? visibleIntervals(p) : []
            for iv in p.visible {
                for col in Int(floor(iv.lowerBound / 64))...Int(floor(iv.upperBound / 64)) {
                    b[col, default: []].append(p)
                }
            }
        }
        bins = b

        // Verdecker (Text, Eingabefelder) – nur wenn kein anderes Fenster davor liegt
        var rows: [Int: [CGRect]] = [:]
        if settings.depthEffect && !settings.behindWindows {
            for (id, rects) in occluders {
                guard let w = windows.first(where: { $0.id == id }) else { continue }
                for r in rects {
                    let g = CGRect(x: w.rect.minX + r.dx, y: w.rect.maxY - r.dTop - r.height, width: r.width, height: r.height)
                    let c = CGPoint(x: g.midX, y: g.midY)
                    if windows.contains(where: { $0.z < w.z && $0.rect.contains(c) }) { continue }
                    for row in Int(floor(g.minY / 64))...Int(floor(g.maxY / 64)) { rows[row, default: []].append(g) }
                }
            }
        }
        occluderRows = rows
    }

    private func visibleIntervals(_ p: Pile) -> [ClosedRange<Double>] {
        let y = p.y
        // Muss auf einem Bildschirm liegen und unter der Menüleiste
        var ivs: [ClosedRange<Double>] = []
        for s in screens where y >= s.frame.minY - 1 && y < s.frame.maxY - 2 {
            let lo = max(p.x0, s.frame.minX), hi = min(p.x0 + p.width, s.frame.maxX)
            if hi - lo > 4 { ivs.append(lo...hi) }
        }
        guard p.kind == .windowTop || p.kind == .element else { return ivs }

        if p.kind == .element, let own = windows.first(where: { $0.id == p.windowID }) {
            guard y > own.rect.minY + 4, y < own.rect.maxY - 4 else { return [] }
            ivs = ivs.compactMap { iv in
                let lo = max(iv.lowerBound, own.rect.minX), hi = min(iv.upperBound, own.rect.maxX)
                return hi - lo > 4 ? lo...hi : nil
            }
        }
        for w in windows where w.z < p.z && w.rect.minY <= y + 1 && w.rect.maxY > y + 1 {
            ivs = ivs.flatMap { iv -> [ClosedRange<Double>] in
                let cutLo = w.rect.minX, cutHi = w.rect.maxX
                if cutHi <= iv.lowerBound || cutLo >= iv.upperBound { return [iv] }
                var out: [ClosedRange<Double>] = []
                if cutLo - iv.lowerBound > 4 { out.append(iv.lowerBound...cutLo) }
                if iv.upperBound - cutHi > 4 { out.append(cutHi...iv.upperBound) }
                return out
            }
            if ivs.isEmpty { break }
        }
        return ivs
    }

    // MARK: Simulation

    private func simulate(dt: Float) {
        let thawRate: Float = settings.snowEnabled ? (settings.thaw ? 0.035 : 0) : 3.0
        let scale = Float(settings.pileSize)
        let slope: Float = 0.9
        for p in piles where p.active {
            let n = p.heights.count
            let cap = p.maxHeight * scale
            var h = p.heights
            if thawRate > 0 { for i in 0..<n { h[i] = max(0, h[i] - thawRate * dt) } }
            // Schüttwinkel: zu steile Stufen rutschen ab
            for _ in 0..<2 {
                for i in 0..<(n - 1) {
                    let diff = h[i] - h[i + 1]
                    if abs(diff) > slope {
                        let move = (abs(diff) - slope) * 0.5
                        if diff > 0 { h[i] -= move; h[i + 1] += move } else { h[i] += move; h[i + 1] -= move }
                    }
                }
            }
            // Leicht glätten → weiche, rollende Verwehungen
            if n > 2 {
                let src = h
                for i in 1..<(n - 1) { h[i] += 0.1 * (src[i - 1] + src[i + 1] - 2 * src[i]) }
            }
            // Ränder abrunden, Überschuss rieselt herunter (Boden hat keine Ränder)
            if p.kind != .ground {
                for i in 0..<n {
                    let allowed = 1.0 + 0.9 * Float(min(i, n - 1 - i))
                    if h[i] > allowed {
                        p.spill += h[i] - allowed
                        h[i] = allowed
                        if p.spill > 4 {
                            p.spill = 0
                            let gx = p.x0 + (i < n / 2 ? -2 : p.width + 2)
                            pendingDebris.append(Debris(pos: SIMD2(gx, p.y + 1), vel: SIMD2(i < n / 2 ? -12 : 12, -10)))
                        }
                    }
                }
            }
            for i in 0..<n where h[i] > cap { h[i] = cap }
            p.heights = h
        }
    }

    // MARK: Abwerfen

    /// Entfernt einen Anteil des Haufens und schleudert ihn als lose Flocken weg.
    func shed(_ p: Pile, fraction: Float, vel: SIMD2<Float>) {
        guard fraction > 0, p.active else { return }
        var removed: Float = 0
        for i in p.heights.indices {
            let r = p.heights[i] * fraction
            p.heights[i] -= r
            removed += r
        }
        spawnDebris(p, amount: removed, vel: vel)
    }

    /// Haufen verschwindet (Fenster zu, Element weg) → Schnee fällt herunter.
    private func drop(_ p: Pile) {
        guard p.active else { return }
        let amount = p.total
        p.heights = p.heights.map { _ in 0 }
        spawnDebris(p, amount: amount, vel: SIMD2(0, -20))
    }

    private func spawnDebris(_ p: Pile, amount: Float, vel: SIMD2<Float>) {
        let count = min(60, Int(amount / 6))
        guard count > 0 else { return }
        for _ in 0..<count {
            let gx = p.x0 + Double.random(in: 0..<p.width)
            let h = Double(p.height(at: gx))
            let jitter = SIMD2(Float.random(in: -40...40), Float.random(in: 0...60))
            pendingDebris.append(Debris(pos: SIMD2(gx, p.y + h + Double.random(in: 0...4)), vel: vel + jitter))
        }
        if pendingDebris.count > 3000 { pendingDebris.removeFirst(pendingDebris.count - 3000) }
    }
}
