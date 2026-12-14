import AppKit
import ApplicationServices
import QuartzCore

/// Findet per Bedienungshilfen (Accessibility) Eingabefelder, Buttons, Bilder und Text in sichtbaren Fenstern.
/// Daraus werden Schneehaufen (Oberkanten) und Verdecker (Flocken fliegen dahinter) gebaut.
final class AXScanner {
    static let shared = AXScanner()

    private let settings = Settings.shared
    private let world = PileWorld.shared
    private let queue = DispatchQueue(label: "de.maxi.flocke.ax", qos: .utility)
    private var timer: Timer?
    private var busy = false
    private var quickBusy = false
    private var quickTimer: Timer?
    private var tickCount = 0
    private var enabledPIDs = Set<pid_t>()   // nur vom Hintergrund-Queue benutzt

    func start() {
        flog("Flocke: Start, Bedienungshilfen \(AXIsProcessTrusted() ? "freigegeben" : "nicht freigegeben")")
        // Keine Systemabfrage beim Start: Flocke läuft auch ohne Freigabe, gefragt wird erst auf Klick.
        timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in self?.tick() }
        quickTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.quickTick() }
        tick()
    }

    func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func tick() {
        let trusted = AXIsProcessTrusted()
        if settings.axTrusted != trusted {
            settings.axTrusted = trusted
            flog("Flocke: Bedienungshilfen \(trusted ? "freigegeben" : "nicht freigegeben")")
        }

        let wanted = settings.appPiles || settings.depthEffect
        guard trusted, wanted, settings.snowEnabled, settings.pilesEnabled, !settings.behindWindows else {
            world.clearElements()
            return
        }
        guard !busy else { return }
        tickCount += 1

        // Vorderstes Fenster immer, zwei weitere sichtbare Fenster seltener
        let candidates = world.windows.filter { $0.layer == 0 && $0.rect.width > 200 && $0.rect.height > 150 }
        var targets = Array(candidates.prefix(1))
        if tickCount % 4 == 0 {
            for w in candidates.dropFirst().prefix(2) where !candidates.contains(where: { $0.z < w.z && $0.rect.contains(w.rect) }) {
                targets.append(w)
            }
        }
        guard !targets.isEmpty else { return }

        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        let wantEdges = settings.appPiles, wantRects = settings.depthEffect
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            var results: [(CGWindowID, [RelEdge], [RelRect])] = []
            for w in targets {
                // CG-Koordinaten (oben links) für Accessibility
                let axRect = CGRect(x: w.rect.minX, y: primaryH - w.rect.maxY, width: w.rect.width, height: w.rect.height)
                if let r = self.scan(pid: w.pid, windowRect: axRect, wantEdges: wantEdges, wantRects: wantRects) {
                    results.append((w.id, r.0, r.1))
                }
            }
            DispatchQueue.main.async {
                self.busy = false
                for (id, edges, rects) in results { self.world.applyScan(windowID: id, edges: edges, rects: rects) }
            }
        }
    }

    /// Alle 0,2 s nur die fokussierte Eingabebox nachführen (wächst beim Tippen, Bild anhängen …).
    private func quickTick() {
        guard settings.axTrusted, settings.appPiles || settings.depthEffect, settings.snowEnabled,
              settings.pilesEnabled, !settings.behindWindows, !quickBusy, !busy,
              let w = world.windows.first(where: { $0.layer == 0 && $0.rect.width > 200 }) else { return }
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        let axRect = CGRect(x: w.rect.minX, y: primaryH - w.rect.maxY, width: w.rect.width, height: w.rect.height)
        quickBusy = true
        queue.async { [weak self] in
            let app = AXUIElementCreateApplication(w.pid)
            AXUIElementSetMessagingTimeout(app, 0.1)
            let box = Self.focusedBox(app: app, windowRect: axRect)
            DispatchQueue.main.async {
                self?.quickBusy = false
                guard let box, let self else { return }
                let inset = min(16, box.width * 0.05)
                let edge = RelEdge(dx: box.minX - axRect.minX + inset, dTop: box.minY - axRect.minY, width: box.width - 2 * inset, maxHeight: 6)
                let rect = RelRect(dx: box.minX - axRect.minX, dTop: box.minY - axRect.minY, width: box.width, height: box.height)
                self.world.moveFocused(windowID: w.id, edge: edge, rect: rect)
            }
        }
    }

    // MARK: Scan (Hintergrund)

    private struct Node {
        let el: AXUIElement
        let depth: Int
        let clip: CGRect
        let ancestors: [CGRect]
    }

    private static let attrs = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute] as CFArray
    private static let leafRoles: Set<String> = ["AXStaticText", "AXTextArea", "AXTextField", "AXImage", "AXButton",
                                                 "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXComboBox", "AXMenuButton",
                                                 "AXSlider", "AXProgressIndicator", "AXValueIndicator"]
    private static let clipRoles: Set<String> = ["AXScrollArea", "AXWebArea", "AXWindow"]

    private func scan(pid: pid_t, windowRect: CGRect, wantEdges: Bool, wantRects: Bool) -> ([RelEdge], [RelRect])? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        if !enabledPIDs.contains(pid) {
            // Chromium/Electron (Chrome, Claude, ChatGPT …) liefern Webinhalte erst damit
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            enabledPIDs.insert(pid)
        }
        var winsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &winsRef) == .success,
              let wins = winsRef as? [AXUIElement] else { return nil }
        guard let win = wins.first(where: { w in
            guard let r = Self.rect(of: w) else { return false }
            return abs(r.minX - windowRect.minX) < 3 && abs(r.minY - windowRect.minY) < 3
                && abs(r.width - windowRect.width) < 3 && abs(r.height - windowRect.height) < 3
        }) else { return nil }

        let deadline = CACurrentMediaTime() + 0.28
        var queue: [Node] = [Node(el: win, depth: 0, clip: windowRect, ancestors: [])]
        var head = 0
        var edges: [(CGRect, Float)] = []
        var rects: [CGRect] = []

        while head < queue.count, head < 7000, CACurrentMediaTime() < deadline {
            let node = queue[head]; head += 1
            var valuesRef: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(node.el, Self.attrs, AXCopyMultipleAttributeOptions(rawValue: 0), &valuesRef) == .success,
                  let values = valuesRef as? [AnyObject], values.count == 4 else { continue }
            let role = values[0] as? String ?? ""
            guard let r = Self.rect(pos: values[1], size: values[2]) else { continue }
            // Außerhalb des sichtbaren Bereichs (weggescrollt) → Teilbaum überspringen
            if node.depth > 0, !r.intersects(node.clip) { continue }
            let clip = Self.clipRoles.contains(role) ? node.clip.intersection(r) : node.clip

            let vis = r.intersection(node.clip)
            switch role {
            case "AXTextArea", "AXTextField", "AXComboBox":
                // Ganze Eingabebox nehmen (umgebende Gruppe, wenn sie eng anliegt)
                let box = Self.composerBox(r, ancestors: Array(node.ancestors.reversed())).intersection(node.clip)
                if box.width >= 50 { rects.append(box) }
                if box.width >= 220 { edges.append((box, 6)) }
            case "AXImage":
                if vis.width >= 80, vis.height >= 40 { rects.append(vis) }
            case "AXStaticText", "AXHeading":
                if vis.width >= 12, vis.height >= 8, vis.height < 400 { rects.append(vis) }
            default: break
            }

            if !Self.leafRoles.contains(role), node.depth < 60, let kids = values[3] as? [AXUIElement] {
                let anc = Array((node.ancestors + [r]).suffix(10))
                for k in kids { queue.append(Node(el: k, depth: node.depth + 1, clip: clip, ancestors: anc)) }
            }
        }

        // Das gerade fokussierte Eingabefeld (z. B. der Prompt) direkt holen – egal wie tief es im Baum liegt
        if let box = Self.focusedBox(app: app, windowRect: windowRect) {
            rects.append(box)
            if box.width >= 220 { edges.append((box, 6)) }
        }

        if ProcessInfo.processInfo.environment["FLOCKE_DEBUG"] != nil || UserDefaults.standard.bool(forKey: "debugAX") {
            flog("Flocke AX: pid \(pid) Knoten \(head)/\(queue.count) Kanten \(edges.count) Verdecker \(rects.count) Zeit \(Int((CACurrentMediaTime() - deadline + 0.28) * 1000)) ms")
        }
        // In Fenster-relative Kanten umrechnen, filtern, Duplikate entfernen
        var out: [RelEdge] = []
        if wantEdges {
            let sorted = edges.sorted { $0.0.width > $1.0.width }
            for (r, h) in sorted {
                let dTop = r.minY - windowRect.minY
                guard dTop >= 14, r.maxY <= windowRect.maxY + 1 else { continue }
                let inset = min(16, r.width * 0.05)
                let e = RelEdge(dx: r.minX - windowRect.minX + inset, dTop: dTop, width: r.width - 2 * inset, maxHeight: h)
                let dup = out.contains { o in
                    abs(o.dTop - e.dTop) < 12 && min(o.dx + o.width, e.dx + e.width) - max(o.dx, e.dx) > 0.5 * min(o.width, e.width)
                }
                if !dup { out.append(e) }
                if out.count >= 2 { break }
            }
        }
        var outRects: [RelRect] = []
        if wantRects {
            for r in rects.prefix(600) where r.width > 0 && r.height > 0 {
                outRects.append(RelRect(dx: r.minX - windowRect.minX, dTop: r.minY - windowRect.minY, width: r.width, height: r.height))
            }
        }
        if ProcessInfo.processInfo.environment["FLOCKE_DEBUG"] != nil {
            flog("Kanten: " + out.prefix(8).map { "(x\(Int($0.dx)) y\(Int($0.dTop)) w\(Int($0.width)))" }.joined(separator: " "))
        }
        return (out, outRects)
    }

    /// Rahmen der Eingabebox, in der gerade getippt wird (falls vorhanden).
    static func focusedBox(app: AXUIElement, windowRect: CGRect) -> CGRect? {
        var focRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focRef) == .success,
              let foc = focRef, CFGetTypeID(foc) == AXUIElementGetTypeID() else { return nil }
        let fe = foc as! AXUIElement
        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(fe, kAXRoleAttribute as CFString, &roleRef)
        guard let role = roleRef as? String, ["AXTextArea", "AXTextField", "AXComboBox"].contains(role),
              let r = rect(of: fe), windowRect.intersects(r) else { return nil }
        var parents: [CGRect] = []
        var cur = fe
        for _ in 0..<10 {
            var parRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(cur, kAXParentAttribute as CFString, &parRef) == .success,
                  let par = parRef, CFGetTypeID(par) == AXUIElementGetTypeID() else { break }
            cur = par as! AXUIElement
            guard let a = rect(of: cur) else { break }
            parents.append(a)
        }
        let box = composerBox(r, ancestors: parents).intersection(windowRect)
        return box.width >= 50 ? box : nil
    }

    /// Sucht vom Textfeld nach außen die sichtbare Eingabebox (z. B. die abgerundete Prompt-Leiste).
    /// Geht so lange nach außen, wie der Rahmen das Feld eng umschließt.
    static func composerBox(_ r: CGRect, ancestors nearestFirst: [CGRect]) -> CGRect {
        var box = r
        for a in nearestFirst {
            guard a.insetBy(dx: -1, dy: -1).contains(r), a.width <= r.width + 140, a.height <= max(r.height * 8, 420) else { break }
            box = a
        }
        return box
    }

    private static func rect(of el: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &s) == .success else { return nil }
        return rect(pos: p, size: s)
    }

    private static func rect(pos: AnyObject?, size: AnyObject?) -> CGRect? {
        guard let pos, let size, CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        guard AXValueGetValue(pos as! AXValue, .cgPoint, &pt), AXValueGetValue(size as! AXValue, .cgSize, &sz) else { return nil }
        return CGRect(origin: pt, size: sz)
    }
}

/// Schreibt Diagnosezeilen nach ~/Library/Logs/Flocke.log
func flog(_ msg: String) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Flocke.log")
    let line = "\(Date()) \(msg)\n"
    if let h = try? FileHandle(forWritingTo: url) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
    } else {
        try? line.write(to: url, atomically: true, encoding: .utf8)
    }
}
