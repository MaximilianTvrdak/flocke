import AppKit
import Combine
import IOKit.ps
import MetalKit

/// Durchsichtiges, klick-durchlässiges Fenster über (oder hinter) allen Fenstern eines Bildschirms.
final class OverlayWindow: NSPanel {
    let renderer: SnowRenderer
    let metalView: MTKView

    init(screen: NSScreen, context: MetalContext) {
        // Ganzer Bildschirm: Schnee auf maximierten Fenstern liegt dann am unteren Rand der Menüleiste
        let frame = screen.frame

        metalView = MTKView(frame: NSRect(origin: .zero, size: frame.size), device: context.device)
        renderer = SnowRenderer(context: context)

        super.init(contentRect: frame,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        metalView.colorPixelFormat = .bgra8Unorm
        metalView.sampleCount = context.sampleCount
        metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        metalView.framebufferOnly = true
        metalView.preferredFramesPerSecond = 60
        metalView.layer?.isOpaque = false
        metalView.autoresizingMask = [.width, .height]
        metalView.delegate = renderer
        contentView = metalView
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func applyLevel(behind: Bool) {
        if behind {
            // Direkt über dem Schreibtisch → normale Fenster verdecken den Schnee.
            level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        } else {
            // Über allen App-Fenstern, aber unter Menüs/Popover.
            level = .statusBar
        }
    }
}

/// Verwaltet ein Overlay pro Bildschirm und reagiert auf Bildschirm- und Einstellungsänderungen.
final class OverlayManager {
    private let context = MetalContext()
    private var windows: [OverlayWindow] = []
    private var bag = Set<AnyCancellable>()
    private let settings = Settings.shared

    init() {
        rebuild()
        settings.$saveBattery.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] saving in self?.applyFrameRate(saving: saving) }
            .store(in: &bag)
        Timer.publish(every: 10, tolerance: 3, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                self.applyFrameRate(saving: self.settings.saveBattery)
            }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.rebuild() }
            .store(in: &bag)
        settings.$behindWindows.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] behind in self?.windows.forEach { $0.applyLevel(behind: behind) } }
            .store(in: &bag)
        settings.$snowEnabled.combineLatest(settings.$lightsEnabled).dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] snow, lights in self?.setVisible(snow || lights) }
            .store(in: &bag)
    }

    /// Akku oder Stromsparmodus → 30 Bilder/s, am Netz 60
    private func applyFrameRate(saving: Bool) {
        let source = IOPSCopyPowerSourcesInfo().map { IOPSGetProvidingPowerSourceType($0.takeRetainedValue()).takeUnretainedValue() as String }
        let lowPower = source == kIOPSBatteryPowerValue || ProcessInfo.processInfo.isLowPowerModeEnabled
        let fps = saving && lowPower ? 30 : 60
        for w in windows where w.metalView.preferredFramesPerSecond != fps { w.metalView.preferredFramesPerSecond = fps }
    }

    private func rebuild() {
        windows.forEach { $0.close() }
        windows = NSScreen.screens.map { OverlayWindow(screen: $0, context: context) }
        windows.forEach { $0.applyLevel(behind: settings.behindWindows) }
        setVisible(settings.snowEnabled || settings.lightsEnabled)
        applyFrameRate(saving: settings.saveBattery)
    }

    private var hideWork: DispatchWorkItem?

    private func setVisible(_ on: Bool) {
        hideWork?.cancel()
        if on {
            for w in windows {
                if w.metalView.isPaused { w.renderer.resetClock() }
                w.metalView.isPaused = false
                w.orderFrontRegardless()
            }
            return
        }
        // Aus: Flocken fallen noch zu Ende, Haufen tauen ab, dann Overlay weg
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.settings.snowEnabled, !self.settings.lightsEnabled else { return }
            for w in self.windows {
                w.metalView.isPaused = true
                w.orderOut(nil)
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 9, execute: work)
    }
}
