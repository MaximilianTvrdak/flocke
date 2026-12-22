import AppKit
import SwiftUI

// MARK: - Fenster

private final class KeyPanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

/// Schwebendes Einstellungsfenster, per ⌃⌥⌘S oder aus dem Menü.
final class SettingsPanelController: NSObject, NSWindowDelegate {
    static let shared = SettingsPanelController()
    private var panel: KeyPanel?
    private let size = NSSize(width: 760, height: 500)

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() { isVisible ? close() : show() }

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            // Auf kleinen Bildschirmen nie über den Rand hinaus
            let y = min(vf.midY - size.height / 2 + vf.height * 0.06, vf.maxY - size.height - 8)
            panel.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: max(y, vf.minY)))
        }
        panel.alphaValue = 0
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1
        }
        NotificationCenter.default.post(name: .flockePanelShown, object: nil)
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }

    private func makePanel() -> KeyPanel {
        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.borderless, .fullSizeContentView],
                         backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.isMovableByWindowBackground = true
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self
        p.onEscape = { [weak self] in self?.close() }
        let host = NSHostingView(rootView: SettingsPanelView(close: { [weak self] in self?.close() }))
        host.frame = NSRect(origin: .zero, size: size)
        p.contentView = host
        return p
    }

    func windowDidResignKey(_ notification: Notification) { close() }
}

extension Notification.Name {
    static let flockePanelShown = Notification.Name("flockePanelShown")
}

// MARK: - Farben

/// Farben für Hell und Dunkel. Das Fenster folgt dem System und wechselt live mit.
private enum Frost {
    static let ice = duo(NSColor(srgbRed: 0.10, green: 0.46, blue: 0.86, alpha: 1), NSColor(srgbRed: 0.56, green: 0.83, blue: 1, alpha: 1))
    static let onIce = duo(.white, NSColor(srgbRed: 0.035, green: 0.06, blue: 0.13, alpha: 1))
    static let night0 = Color(red: 0.035, green: 0.06, blue: 0.13)
    static let night1 = Color(red: 0.09, green: 0.15, blue: 0.29)
    static let glassTop = duo(NSColor(srgbRed: 0.95, green: 0.98, blue: 1, alpha: 0.80), NSColor(srgbRed: 0.09, green: 0.15, blue: 0.29, alpha: 0.78))
    static let glassBottom = duo(NSColor(srgbRed: 0.83, green: 0.91, blue: 0.985, alpha: 0.88), NSColor(srgbRed: 0.035, green: 0.06, blue: 0.13, alpha: 0.9))
    static let hairline = duo(ink.withAlphaComponent(0.09), NSColor.white.withAlphaComponent(0.08))
    static let edgeTop = duo(NSColor.white.withAlphaComponent(0.95), NSColor.white.withAlphaComponent(0.22))
    static let edgeBottom = duo(ink.withAlphaComponent(0.10), NSColor.white.withAlphaComponent(0.05))
    static let flake = duo(NSColor(srgbRed: 0.10, green: 0.46, blue: 0.86, alpha: 1), NSColor.white.withAlphaComponent(0.95))
    static let knobEdge = duo(ink.withAlphaComponent(0.18), .clear)
    static let sliderEnd = duo(NSColor(srgbRed: 0.30, green: 0.68, blue: 1, alpha: 1), .white)

    private static let ink = NSColor(srgbRed: 0.05, green: 0.11, blue: 0.23, alpha: 1)

    /// Schrift. Die Deckkraft gilt für Dunkel; auf hellem Grund braucht leise Schrift mehr, um lesbar zu bleiben.
    static func text(_ o: Double = 1) -> Color { duo(ink.withAlphaComponent(o >= 0.9 ? o : min(0.85, 0.42 + o * 0.5)), NSColor.white.withAlphaComponent(o)) }
    /// Erhabene Flächen: ausgewählte Reiter, Knöpfe, Tasten.
    static func raised(_ o: Double) -> Color { duo(NSColor.white.withAlphaComponent(min(0.92, o * 6.5)), NSColor.white.withAlphaComponent(o)) }
    static func rim(_ o: Double) -> Color { duo(ink.withAlphaComponent(o * 0.8), NSColor.white.withAlphaComponent(o)) }
    /// Vertiefte Flächen hinter Auswahlreihen.
    static func sunken(_ o: Double) -> Color { duo(ink.withAlphaComponent(o * 0.28), NSColor.black.withAlphaComponent(o)) }

    private static func duo(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
}

// MARK: - Hauptansicht

private enum Tab: String, CaseIterable, Identifiable {
    case snow = "Schnee", piles = "Haufen", lights = "Lichter", general = "Allgemein"
    var id: String { rawValue }
}

struct SettingsPanelView: View {
    let close: () -> Void
    @ObservedObject private var s = Settings.shared
    @AppStorage("panelTab") private var tab: Tab = .snow
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = false
    @State private var appeared = false
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            PreviewScene()
                .frame(width: 300)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(10)

            VStack(alignment: .leading, spacing: 0) {
                tabBar
                    .padding(.top, 22)
                    .padding(.bottom, 14)
                ScrollView(.vertical, showsIndicators: false) {
                    Group {
                        switch tab {
                        case .snow: snowTab
                        case .piles: pilesTab
                        case .lights: lightsTab
                        case .general: generalTab
                        }
                    }
                    .transition(.opacity.combined(with: .offset(y: 6)))
                    .padding(.bottom, 12)
                }
                Spacer(minLength: 0)
                footer
            }
            .padding(.trailing, 26)
            .padding(.leading, 14)
        }
        .frame(width: 760, height: 500)
        .background(glassBackground)
        .tint(Frost.ice)
        .scaleEffect(appeared ? 1 : 0.965)
        .opacity(appeared ? 1 : 0)
        .onAppear { withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { appeared = true } }
        .onReceive(NotificationCenter.default.publisher(for: .flockePanelShown)) { _ in
            appeared = false
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { appeared = true }
        }
    }

    private var glassBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        return ZStack {
            VisualEffect()
            LinearGradient(colors: [Frost.glassTop, Frost.glassBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(LinearGradient(colors: [Frost.edgeTop, Frost.edgeBottom], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }

    // MARK: Tabs

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases) { t in
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { tab = t }
                } label: {
                    Text(t.rawValue)
                        .font(.system(size: 13, weight: tab == t ? .semibold : .medium))
                        .foregroundStyle(tab == t ? Frost.text() : Frost.text(0.55))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background {
                            if tab == t {
                                Capsule().fill(Frost.raised(0.12))
                                    .overlay(Capsule().strokeBorder(Frost.rim(0.10)))
                                    .matchedGeometryEffect(id: "tab", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private var snowTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            LevelPicker(level: Binding(get: { s.level }, set: { v in withAnimation(.snappy) { s.level = v } }))
                .padding(.bottom, 12)
            SchnellwahlRow()
                .padding(.bottom, 12)
            Group {
                SettingRow("Flocken", "Weich und modern oder klassisch aus Pixeln") {
                    StylePicker(style: $s.style)
                }
                SettingRow("Tempo", nil) {
                    FrostSlider(value: $s.speed, range: 0.3...2.0, labels: ("langsam", "schnell"))
                }
                SettingRow("Wind", nil) {
                    FrostSlider(value: $s.wind, range: -1...1, centered: true, labels: ("← links", "rechts →"))
                }
                SettingRow("Flocken-Größe", nil) {
                    FrostSlider(value: $s.flakeScale, range: 0.7...1.8, labels: ("zierlich", "riesig"))
                }
                SettingRow("Sturmböen", "Regelmäßig ein kräftiger Windstoß") {
                    Toggle("", isOn: $s.gusts).labelsHidden()
                }
                SettingRow("Hinter den Fenstern", "Schnee fällt nur auf den Schreibtisch") {
                    Toggle("", isOn: $s.behindWindows).labelsHidden()
                }
                SettingRow("Tiefe", "Viele Flocken fliegen hinter Text und Eingabefeldern durch", needsAX: true) {
                    Toggle("", isOn: $s.depthEffect).labelsHidden()
                }
                SettingRow("Maus pustet", "Der Zeiger wirbelt Flocken auf", last: true) {
                    Toggle("", isOn: $s.mouseBlow).labelsHidden()
                }
            }
            .disabled(!s.snowEnabled)
            .opacity(s.snowEnabled ? 1 : 0.4)
        }
        .toggleStyle(.switch)
    }

    private var pilesTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow("Schnee bleibt liegen", "Auf deinen Fenstern und in Apps") {
                Toggle("", isOn: $s.pilesEnabled).labelsHidden()
            }
            Group {
                SettingRow("Auf Fenstern", "Oberkanten sammeln Schnee, er fährt beim Ziehen mit") {
                    Toggle("", isOn: $s.windowPiles).labelsHidden()
                }
                SettingRow("In Apps", "Nur große Eingabefelder, z. B. dein Prompt", needsAX: true) {
                    Toggle("", isOn: $s.appPiles).labelsHidden()
                }
                SettingRow("Am unteren Rand", "Bildschirmboden und Dock") {
                    Toggle("", isOn: $s.groundPiles).labelsHidden()
                }
                SettingRow("Höhe", nil) {
                    FrostSlider(value: $s.pileSize, range: 0.5...1.8, labels: ("flach", "hoch"))
                }
                SettingRow("Abtauen", "Haufen schmelzen langsam wieder") {
                    Toggle("", isOn: $s.thaw).labelsHidden()
                }
                SettingRow("Abschütteln", "Fenster schnell hin und her bewegen – oder hier alles auf einmal", last: true) {
                    Button {
                        s.shakeAllRequest += 1
                    } label: {
                        Text("Alles abschütteln")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Capsule().fill(Frost.raised(0.12)))
                            .overlay(Capsule().strokeBorder(Frost.rim(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .disabled(!s.pilesEnabled)
            .opacity(s.pilesEnabled ? 1 : 0.4)
        }
        .toggleStyle(.switch)
    }

    private var lightsTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow("Lichterkette", "Hängt unter der Menüleiste und leuchtet sanft") {
                Toggle("", isOn: $s.lightsEnabled).labelsHidden()
            }
            Group {
                SettingRow("Platz", nil) {
                    ChipPicker(options: [(false, "Oben"), (true, "Rundherum")], selection: $s.lightsAround, id: "place")
                }
                SettingBlock("Birnen") {
                    HStack(spacing: 6) {
                        ForEach(BulbStyle.allCases) { st in
                            BulbTile(style: st, selected: s.bulbStyle == st, palette: s.lightColors.palette) {
                                withAnimation(.snappy) { s.bulbStyle = st }
                            }
                        }
                    }
                }
                SettingBlock("Muster") {
                    ChipPicker(options: LightPattern.allCases.map { ($0, $0.label) }, selection: $s.lightPattern, id: "pattern")
                }
                SettingBlock("Farben") {
                    HStack(spacing: 14) {
                        ForEach(LightColors.allCases) { c in
                            Swatch(colors: c.palette, label: c.label, selected: s.lightColors == c) {
                                withAnimation(.snappy) { s.lightColors = c }
                            }
                        }
                    }
                }
                SettingRow("Größe", nil) {
                    FrostSlider(value: $s.bulbSize, range: 0.7...1.5, labels: ("zierlich", "groß"))
                }
                SettingRow("Tempo", nil, last: true) {
                    FrostSlider(value: $s.lightSpeed, range: 0.3...3.0, labels: ("ruhig", "flott"))
                }
            }
            .disabled(!s.lightsEnabled)
            .opacity(s.lightsEnabled ? 1 : 0.4)
        }
        .toggleStyle(.switch)
    }

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow("Symbol in der Menüleiste", "Aus: Einstellungen nur über ⌃⌥⌘S oder Flocke erneut öffnen") {
                Toggle("", isOn: $showMenuBarIcon).labelsHidden()
            }
            SettingRow("Bedienungshilfen", s.axTrusted
                       ? "Freigegeben – Flocke erkennt Eingabefelder und Text"
                       : "Nötig für Schnee in Apps und den Tiefen-Effekt") {
                if s.axTrusted {
                    Label("Aktiv", systemImage: "checkmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Frost.ice)
                } else {
                    Button {
                        AXScanner.shared.requestAccess()
                    } label: {
                        Text("Freigeben …")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Frost.onIce)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Capsule().fill(Frost.ice))
                    }
                    .buttonStyle(.plain)
                }
            }
            SettingRow("Akku schonen", "Im Akkubetrieb weniger Bilder pro Sekunde") {
                Toggle("", isOn: $s.saveBattery).labelsHidden()
            }
            SettingRow("Bei Anmeldung starten", nil) {
                Toggle("", isOn: Binding(get: { s.launchAtLogin }, set: { s.launchAtLogin = $0 })).labelsHidden()
            }
            SettingRow("Tastenkürzel", "Öffnet und schließt dieses Fenster", last: true) {
                Keycaps(keys: ["⌃", "⌥", "⌘", "S"])
            }
        }
        .toggleStyle(.switch)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Keycaps(keys: ["esc"], small: true)
            Text("schließen").font(.system(size: 11)).foregroundStyle(Frost.text(0.4))
            Spacer()
            Button {
                NSApp.terminate(nil)
            } label: {
                Text("Flocke beenden")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Frost.text(0.5))
            }
            .buttonStyle(.plain)
        }
        .padding(.bottom, 20)
        .padding(.top, 8)
    }
}

// MARK: - Bausteine

private struct SettingRow<Control: View>: View {
    let title: String
    let detail: String?
    let needsAX: Bool
    let last: Bool
    @ViewBuilder let control: () -> Control
    @ObservedObject private var s = Settings.shared

    init(_ title: String, _ detail: String?, needsAX: Bool = false, last: Bool = false, @ViewBuilder control: @escaping () -> Control) {
        self.title = title
        self.detail = detail
        self.needsAX = needsAX
        self.last = last
        self.control = control
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Frost.text(0.92))
                        if needsAX && !s.axTrusted {
                            Text("Freigabe nötig")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Frost.ice)
                                .padding(.horizontal, 6).padding(.vertical, 1.5)
                                .background(Capsule().fill(Frost.ice.opacity(0.14)))
                        }
                    }
                    if let detail {
                        Text(detail).font(.system(size: 11.5)).foregroundStyle(Frost.text(0.45))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                control()
            }
            .padding(.vertical, 11)
            if !last { Rectangle().fill(Frost.hairline).frame(height: 1) }
        }
    }
}

/// Titel oben, Inhalt in voller Breite darunter.
private struct SettingBlock<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Frost.text(0.92))
            content()
        }
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Frost.hairline).frame(height: 1) }
    }
}

private struct ChipPicker<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    let id: String
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let (value, label) = options[i]
                let on = selection == value
                Button {
                    withAnimation(.snappy) { selection = value }
                } label: {
                    Text(label)
                        .font(.system(size: 11.5, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Frost.text() : Frost.text(0.5))
                        .lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background {
                            if on { Capsule().fill(Frost.raised(0.14)).matchedGeometryEffect(id: id, in: ns) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Frost.sunken(0.25)))
    }
}

/// Kachel mit gezeichneter Birne.
private struct BulbTile: View {
    let style: BulbStyle
    let selected: Bool
    let palette: [SIMD3<Float>]
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Canvas { ctx, size in
                    let c = palette[min(1, palette.count - 1)]
                    let color = Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
                    let mid = CGPoint(x: size.width / 2, y: size.height / 2 + 2)
                    ctx.fill(Path(ellipseIn: CGRect(x: mid.x - 16, y: mid.y - 14, width: 32, height: 32)),
                             with: .radialGradient(Gradient(colors: [color.opacity(selected ? 0.55 : 0.3), scheme == .light ? color.opacity(0) : .clear]), center: mid, startRadius: 0, endRadius: 16))
                    switch style {
                    case .fairy:
                        ctx.fill(Path(ellipseIn: CGRect(x: mid.x - 3, y: mid.y - 3, width: 6, height: 6)), with: .color(color))
                    case .pixel:
                        for (dx, dy, w) in [(-3.0, -3.0, 6.0), (-4.5, 0.0, 9.0), (-4.5, 3.0, 9.0), (-3.0, 6.0, 6.0), (-1.5, 9.0, 3.0)] {
                            ctx.fill(Path(CGRect(x: mid.x + dx, y: mid.y + dy - 4, width: w, height: 3)), with: .color(color))
                        }
                        ctx.fill(Path(CGRect(x: mid.x - 2, y: mid.y - 10, width: 4, height: 3)), with: .color(Color(red: 0.12, green: 0.3, blue: 0.16)))
                    default:
                        let (w, h): (Double, Double) = style == .globe ? (14, 14) : (style == .mini ? (7, 13) : (11, 16))
                        var body = Path()
                        if style == .globe {
                            body = Path(ellipseIn: CGRect(x: mid.x - w / 2, y: mid.y - h / 2 + 2, width: w, height: h))
                        } else {
                            body.move(to: CGPoint(x: mid.x - w / 2, y: mid.y - h / 2 + 3))
                            body.addQuadCurve(to: CGPoint(x: mid.x, y: mid.y + h / 2 + 2), control: CGPoint(x: mid.x - w / 2, y: mid.y + h / 4))
                            body.addQuadCurve(to: CGPoint(x: mid.x + w / 2, y: mid.y - h / 2 + 3), control: CGPoint(x: mid.x + w / 2, y: mid.y + h / 4))
                            body.addQuadCurve(to: CGPoint(x: mid.x - w / 2, y: mid.y - h / 2 + 3), control: CGPoint(x: mid.x, y: mid.y - h / 2 - 1))
                        }
                        ctx.fill(body, with: .color(color))
                        ctx.fill(Path(roundedRect: CGRect(x: mid.x - 3, y: mid.y - h / 2 - 3, width: 6, height: 5), cornerRadius: 1),
                                 with: .color(Color(red: 0.12, green: 0.3, blue: 0.16)))
                    }
                }
                .frame(width: 40, height: 34)
                Text(style.label)
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Frost.text() : Frost.text(0.5))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Frost.raised(selected ? 0.11 : 0.03)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Frost.rim(selected ? 0.16 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Runder Farbkreis aus der Palette.
private struct Swatch: View {
    let colors: [SIMD3<Float>]
    let label: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    ForEach(colors.indices, id: \.self) { i in
                        let c = colors[i]
                        Circle()
                            .trim(from: Double(i) / Double(colors.count), to: Double(i + 1) / Double(colors.count))
                            .stroke(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)), lineWidth: 11)
                            .rotationEffect(.degrees(-90))
                    }
                }
                .frame(width: 22, height: 22)
                .padding(4)
                .overlay(Circle().strokeBorder(Frost.text(0.9).opacity(selected ? 1 : 0), lineWidth: 1.5))
                Text(label)
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Frost.text() : Frost.text(0.5))
                    .lineLimit(1).fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Aus · Leicht · Mittel · Stark · Sturm – mit wachsender Flockendichte als Grafik.
private struct LevelPicker: View {
    @Binding var level: Int
    @Namespace private var ns
    private let names = ["Aus", "Leicht", "Mittel", "Stark", "Sturm"]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<5, id: \.self) { i in
                let value = i - 1
                let selected = level == value
                Button { level = value } label: {
                    VStack(spacing: 7) {
                        Dots(count: [0, 3, 6, 10, 16][i], selected: selected)
                            .frame(width: 30, height: 22)
                        Text(names[i])
                            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Frost.text() : Frost.text(0.5))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Frost.raised(0.11))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Frost.rim(0.12)))
                                .matchedGeometryEffect(id: "level", in: ns)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Frost.sunken(0.22)))
    }

    private struct Dots: View {
        let count: Int
        let selected: Bool
        var body: some View {
            Canvas { ctx, size in
                if count == 0 {
                    var p = Path()
                    p.move(to: CGPoint(x: size.width * 0.3, y: size.height * 0.5))
                    p.addLine(to: CGPoint(x: size.width * 0.7, y: size.height * 0.5))
                    ctx.stroke(p, with: .color(Frost.text(selected ? 0.8 : 0.35)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    return
                }
                for k in 0..<count {
                    let fx = fract(sin(Double(k) * 12.9898 + 4.1) * 43758.5453)
                    let fy = fract(sin(Double(k) * 78.233 + 1.7) * 12345.678)
                    let r = 0.9 + 1.4 * fract(Double(k) * 0.618)
                    let rect = CGRect(x: fx * (size.width - 4) + 2 - r, y: fy * (size.height - 4) + 2 - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(selected ? Frost.flake : Frost.text(0.4)))
                }
            }
        }
    }
}

/// Ein-Klick-Presets: setzen Stärke, Wind und Tempo gleichzeitig.
private struct SchnellwahlRow: View {
    @ObservedObject private var s = Settings.shared
    private let presets: [(String, Intensity, Double, Double)] = [
        ("Ruhe", .light, 0.0, 0.6),
        ("Normal", .medium, 0.15, 1.0),
        ("Sturm", .blizzard, 0.7, 1.8),
    ]
    var body: some View {
        HStack(spacing: 6) {
            ForEach(presets, id: \.0) { name, inten, wind, speed in
                Button {
                    withAnimation(.snappy) {
                        s.snowEnabled = true
                        s.intensity = inten
                        s.wind = wind
                        s.speed = speed
                    }
                } label: {
                    Text(name)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Frost.text(0.7))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(Frost.raised(0.08)))
                        .overlay(Capsule().strokeBorder(Frost.rim(0.10)))
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Text("Setzt alles auf einmal").font(.system(size: 10)).foregroundStyle(Frost.text(0.3))
        }
    }
}

private struct StylePicker: View {
    @Binding var style: FlakeStyle
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 2) {
            ForEach(FlakeStyle.allCases) { st in
                Button {
                    withAnimation(.snappy) { style = st }
                } label: {
                    Text(st.label)
                        .font(.system(size: 12, weight: style == st ? .semibold : .medium,
                                      design: st == .modern ? .default : .monospaced))
                        .foregroundStyle(style == st ? Frost.text() : Frost.text(0.5))
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background {
                            if style == st {
                                Capsule().fill(Frost.raised(0.14)).matchedGeometryEffect(id: "style", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Frost.sunken(0.25)))
    }
}

/// Schmaler Regler mit leuchtender Füllung; „centered“ füllt von der Mitte aus.
private struct FrostSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var centered = false
    var labels: (String, String)? = nil
    @State private var dragging = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width
                let t = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
                let knobX = CGFloat(t) * (w - 16) + 8
                let startX = centered ? w / 2 : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Frost.rim(0.14)).frame(height: 4)
                    Capsule()
                        .fill(LinearGradient(colors: [Frost.ice.opacity(0.7), Frost.sliderEnd], startPoint: .leading, endPoint: .trailing))
                        .frame(width: abs(knobX - startX), height: 4)
                        .offset(x: min(startX, knobX))
                    if centered {
                        Rectangle().fill(Frost.rim(0.3)).frame(width: 1, height: 8).offset(x: w / 2)
                    }
                    Circle()
                        .fill(.white)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(Frost.knobEdge, lineWidth: 0.5))
                        .shadow(color: Frost.ice.opacity(dragging ? 0.8 : 0.35), radius: dragging ? 8 : 4)
                        .scaleEffect(dragging ? 1.15 : 1)
                        .offset(x: knobX - 8)
                }
                .frame(height: 18)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        withAnimation(.snappy(duration: 0.15)) { dragging = true }
                        var nt = Double((g.location.x - 8) / (w - 16))
                        nt = min(max(nt, 0), 1)
                        var v = range.lowerBound + nt * (range.upperBound - range.lowerBound)
                        if centered, abs(v) < 0.06 { v = 0 }   // rastet in der Mitte ein
                        value = v
                    }
                    .onEnded { _ in withAnimation(.snappy) { dragging = false } })
            }
            .frame(height: 18)
            if let labels {
                HStack {
                    Text(labels.0)
                    Spacer()
                    Text(labels.1)
                }
                .font(.system(size: 10))
                .foregroundStyle(Frost.text(0.35))
            }
        }
        .frame(width: 200)
    }
}

private struct Keycaps: View {
    let keys: [String]
    var small = false
    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { k in
                Text(k)
                    .font(.system(size: small ? 10 : 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Frost.text(0.85))
                    .frame(minWidth: small ? 26 : 24, minHeight: small ? 18 : 24)
                    .padding(.horizontal, small ? 4 : 2)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Frost.raised(0.10)))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Frost.rim(0.14)))
            }
        }
    }
}

private struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private func fract(_ x: Double) -> Double { x - floor(x) }

// MARK: - Live-Vorschau

/// Kleine Winterlandschaft, die die aktuellen Einstellungen live zeigt: nachts mit Mond, im hellen Modus am Tag mit Sonne.
private struct PreviewScene: View {
    @ObservedObject private var s = Settings.shared
    @Environment(\.colorScheme) private var scheme
    private var day: Bool { scheme == .light }

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                draw(ctx: &ctx, size: size, t: t)
            }
        }
        .background(LinearGradient(colors: day ? [Color(red: 0.25, green: 0.52, blue: 0.83), Color(red: 0.52, green: 0.74, blue: 0.93)] : [Frost.night1, Frost.night0], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .bottomLeading) { caption.padding(22) }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Flocke")
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: Color(red: 0.05, green: 0.2, blue: 0.42).opacity(day ? 0.4 : 0), radius: 5)
            Text(status)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(day ? 0.95 : 0.6))
                .shadow(color: Color(red: 0.05, green: 0.2, blue: 0.42).opacity(day ? 0.55 : 0), radius: 3)
                .contentTransition(.numericText())
                .animation(.snappy, value: status)
        }
    }

    private var status: String {
        guard s.snowEnabled else { return "Pause – es schneit gerade nicht" }
        return "Es schneit · \(s.intensity.label)"
    }

    private func draw(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let w = size.width, h = size.height
        // Mondschein oder Wintersonne
        let moon = CGRect(x: w - 92, y: 34, width: 44, height: 44)
        ctx.fill(Path(ellipseIn: moon.insetBy(dx: -50, dy: -50)),
                 with: .radialGradient(Gradient(colors: [Color.white.opacity(day ? 0.38 : 0.10), day ? .white.opacity(0) : .clear]),
                                       center: CGPoint(x: moon.midX, y: moon.midY), startRadius: 0, endRadius: 80))
        ctx.fill(Path(ellipseIn: moon), with: .color(day ? Color(red: 1, green: 0.97, blue: 0.86) : Color(red: 0.93, green: 0.95, blue: 1.0).opacity(0.9)))
        if !day { ctx.fill(Path(ellipseIn: moon.offsetBy(dx: 10, dy: -6)), with: .color(Frost.night1)) }

        // Lichterkette
        if s.lightsEnabled {
            let pal = s.lightColors.palette
            var wire = Path()
            let span = 60.0, sag = 8.0, y0 = 6.0
            let spans = Int(ceil(w / span))
            for k in 0..<spans {
                let a = Double(k) * span
                wire.move(to: CGPoint(x: a, y: y0))
                wire.addQuadCurve(to: CGPoint(x: a + span, y: y0), control: CGPoint(x: a + span / 2, y: y0 + sag * 2))
            }
            ctx.stroke(wire, with: .color(Color(red: 0.1, green: 0.2, blue: 0.12)), lineWidth: 1.2)
            let per = s.bulbStyle == .fairy ? 4 : 2
            var idx = 0
            for k in 0..<spans {
                for j in 0..<per {
                    let u = (Double(j) + 0.5) / Double(per)
                    let x = Double(k) * span + u * span
                    let y = y0 + 4 * sag * u * (1 - u)
                    let c = pal[idx % pal.count]
                    let col = Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
                    let b = previewBrightness(idx, t: t * max(0.2, s.lightSpeed))
                    let r = s.bulbStyle == .fairy ? 2.0 : (s.bulbStyle == .mini ? 3.0 : 4.2)
                    let center = CGPoint(x: x, y: y + r + 2)
                    ctx.fill(Path(ellipseIn: CGRect(x: center.x - r * 4, y: center.y - r * 4, width: r * 8, height: r * 8)),
                             with: .radialGradient(Gradient(colors: [col.opacity(0.45 * b), day ? col.opacity(0) : .clear]), center: center, startRadius: 0, endRadius: r * 4))
                    if s.bulbStyle == .pixel {
                        ctx.fill(Path(CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2.4)), with: .color(col.opacity(0.4 + 0.6 * b)))
                    } else {
                        ctx.fill(Path(ellipseIn: CGRect(x: center.x - r * 0.8, y: center.y - r, width: r * 1.6, height: r * 2.2)), with: .color(col.opacity(0.4 + 0.6 * b)))
                    }
                    idx += 1
                }
            }
        }

        // Mini-Fenster mit Eingabefeld
        let win = CGRect(x: 28, y: h * 0.36, width: w - 56, height: h * 0.30)
        let winPath = Path(roundedRect: win, cornerRadius: 12, style: .continuous)
        ctx.fill(winPath, with: .color(Color.white.opacity(day ? 0.24 : 0.07)))
        ctx.stroke(winPath, with: .color(Color.white.opacity(day ? 0.45 : 0.14)), lineWidth: 1)
        for (i, c) in [Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.2), Color(red: 0.2, green: 0.8, blue: 0.35)].enumerated() {
            ctx.fill(Path(ellipseIn: CGRect(x: win.minX + 12 + Double(i) * 13, y: win.minY + 11, width: 8, height: 8)), with: .color(c.opacity(0.85)))
        }
        for k in 0..<3 {
            let lw = [0.62, 0.48, 0.55][k] * (win.width - 32)
            ctx.fill(Path(roundedRect: CGRect(x: win.minX + 16, y: win.minY + 34 + Double(k) * 12, width: lw, height: 5), cornerRadius: 2.5),
                     with: .color(Color.white.opacity(day ? 0.5 : 0.13)))
        }
        let input = CGRect(x: win.minX + 14, y: win.maxY - 34, width: win.width - 28, height: 22)
        ctx.fill(Path(roundedRect: input, cornerRadius: 11, style: .continuous), with: .color(Color.white.opacity(day ? 0.34 : 0.10)))
        ctx.draw(Text("Schreib etwas …").font(.system(size: 9.5)).foregroundColor(.white.opacity(day ? 0.95 : 0.4)),
                 at: CGPoint(x: input.minX + 12, y: input.midY), anchor: .leading)

        // Flocken (deterministisch, braucht keinen Zustand)
        let counts = [0, 26, 60, 120, 230]
        let n = s.snowEnabled ? counts[s.intensity.rawValue + 1] : 0
        let pixel = s.style == .pixel
        let behindRects = s.depthEffect ? [input] : []
        for i in 0..<n {
            let a = fract(sin(Double(i) * 12.9898) * 43758.5453)
            let b = fract(sin(Double(i) * 78.233) * 9631.17)
            let c = fract(sin(Double(i) * 39.425) * 2717.31)
            let depth = pow(a, 1.6)
            let speed = (14 + 34 * depth) * s.speed
            let y = fract((t * speed) / (h + 20) + b) * (h + 20) - 10
            var x = c * w + s.wind * 45 * (0.4 + 0.8 * depth) * t / 3 + sin(t * (0.6 + c) + a * 6) * 5
            x = x.truncatingRemainder(dividingBy: w); if x < 0 { x += w }
            let p = CGPoint(x: x, y: y)
            if depth < 0.6, behindRects.contains(where: { $0.contains(p) }) { continue }
            let opacity = 0.35 + 0.6 * depth
            let fs = max(0.5, s.flakeScale)
            if s.style == .blocks {
                let sz = (depth > 0.7 ? 5.0 : (depth > 0.4 ? 4.0 : 3.0)) * fs
                let r = CGRect(x: floor(x / 1.5) * 1.5, y: floor(y / 1.5) * 1.5, width: sz, height: sz)
                ctx.fill(Path(r), with: .color(.white.opacity(opacity)))
                ctx.fill(Path(CGRect(x: r.minX, y: r.maxY - sz / 4, width: sz, height: sz / 4)), with: .color(Color(red: 0.7, green: 0.78, blue: 0.88).opacity(opacity)))
            } else if pixel {
                let sz = (depth > 0.6 ? 3.0 : 1.5) * fs
                ctx.fill(Path(CGRect(x: floor(x / 1.5) * 1.5, y: floor(y / 1.5) * 1.5, width: sz, height: sz)), with: .color(.white.opacity(opacity)))
            } else {
                let r = (0.7 + 1.9 * depth) * fs
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(opacity)))
            }
        }

        // Haufen
        let grow = s.snowEnabled ? 1.0 : 0.25
        let scale = s.pileSize * grow
        if s.pilesEnabled && s.windowPiles { drift(&ctx, on: win.minX + 4, to: win.maxX - 4, y: win.minY, height: 9 * scale, seed: 1, pixel: pixel) }
        if s.pilesEnabled && s.appPiles { drift(&ctx, on: input.minX + 6, to: input.maxX - 6, y: input.minY, height: 5 * scale, seed: 2, pixel: pixel) }
        if s.pilesEnabled && s.groundPiles { drift(&ctx, on: -4, to: w + 4, y: h, height: 16 * scale, seed: 3, pixel: pixel) }
    }

    private func previewBrightness(_ i: Int, t: Double) -> Double {
        let n = 20.0
        switch s.lightPattern {
        case .twinkle: return 0.5 + 0.5 * sin(t * (1 + Double(i % 5) * 0.37) + Double(i) * 1.7)
        case .chase: return ((Double(i) - t * 5).truncatingRemainder(dividingBy: 3) + 3).truncatingRemainder(dividingBy: 3) < 1 ? 1 : 0.2
        case .wave: return 0.25 + 0.75 * (0.5 + 0.5 * sin(Double(i) * 0.45 - t * 2.6))
        case .meteor:
            let d = (t * 14).truncatingRemainder(dividingBy: n + 14) - Double(i)
            return d >= 0 && d < 12 ? max(0.18, exp(-d * 0.32)) : 0.18
        case .steady: return 0.9
        }
    }

    private func drift(_ ctx: inout GraphicsContext, on x0: Double, to x1: Double, y: Double, height: Double, seed: Double, pixel: Bool) {
        guard height > 0.5 else { return }
        var path = Path()
        path.move(to: CGPoint(x: x0, y: y + 1))
        let steps = Int((x1 - x0) / (pixel ? 3 : 4))
        for k in 0...steps {
            let u = Double(k) / Double(steps)
            let edge = min(1, min(u, 1 - u) * 7)
            let wave = 0.72 + 0.18 * sin(u * 9 + seed * 2) + 0.1 * sin(u * 23 + seed)
            var hh = height * wave * edge
            if pixel { hh = floor(hh / 1.5) * 1.5 }
            path.addLine(to: CGPoint(x: x0 + u * (x1 - x0), y: y - hh))
        }
        path.addLine(to: CGPoint(x: x1, y: y + 1))
        path.closeSubpath()
        ctx.fill(path, with: .linearGradient(Gradient(colors: [.white, Color(red: 0.78, green: 0.85, blue: 0.95)]),
                                            startPoint: CGPoint(x: 0, y: y - height), endPoint: CGPoint(x: 0, y: y + 1)))
    }
}
