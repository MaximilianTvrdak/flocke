import Foundation
import Combine
import ServiceManagement

enum Intensity: Int, CaseIterable, Identifiable {
    case light, medium, heavy, blizzard
    var id: Int { rawValue }

    var label: String {
        switch self {
        case .light: "Leicht"
        case .medium: "Mittel"
        case .heavy: "Stark"
        case .blizzard: "Sturm"
        }
    }

    /// Flocken pro 1 Mio. pt² Bildschirmfläche
    var density: Double {
        switch self {
        case .light: 70
        case .medium: 180
        case .heavy: 380
        case .blizzard: 850
        }
    }
}

enum FlakeStyle: Int, CaseIterable, Identifiable {
    case modern, pixel, blocks
    var id: Int { rawValue }
    var label: String { ["Modern", "Pixel", "Blöcke"][rawValue] }
}

enum BulbStyle: Int, CaseIterable, Identifiable {
    case classic, globe, mini, fairy, pixel
    var id: Int { rawValue }
    var label: String { ["Klassisch", "Kugel", "Mini", "Lichterkette", "Pixel"][rawValue] }
}

enum LightPattern: Int, CaseIterable, Identifiable {
    case twinkle, chase, wave, meteor, steady
    var id: Int { rawValue }
    var label: String { ["Funkeln", "Lauflicht", "Welle", "Sternschnuppe", "Ruhig"][rawValue] }
}

enum LightColors: Int, CaseIterable, Identifiable {
    case multi, warm, ice, candy, gold
    var id: Int { rawValue }
    var label: String { ["Bunt", "Warmweiß", "Eisblau", "Zuckerstange", "Gold"][rawValue] }
    var palette: [SIMD3<Float>] {
        switch self {
        case .multi: [SIMD3(1, 0.2, 0.18), SIMD3(0.2, 0.88, 0.35), SIMD3(0.25, 0.5, 1), SIMD3(1, 0.78, 0.18), SIMD3(1, 0.45, 0.12)]
        case .warm: [SIMD3(1, 0.82, 0.55)]
        case .ice: [SIMD3(0.5, 0.82, 1), SIMD3(0.88, 0.96, 1), SIMD3(0.3, 0.58, 1)]
        case .candy: [SIMD3(1, 0.18, 0.24), SIMD3(1, 0.96, 0.94)]
        case .gold: [SIMD3(1, 0.74, 0.3), SIMD3(1, 0.58, 0.18), SIMD3(1, 0.86, 0.5)]
        }
    }
}

/// Zentrale Einstellungen, in UserDefaults gespeichert.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    // Schnee
    @Published var snowEnabled: Bool { didSet { d.set(snowEnabled, forKey: "snowEnabled") } }
    @Published var intensity: Intensity { didSet { d.set(intensity.rawValue, forKey: "intensity") } }
    @Published var style: FlakeStyle { didSet { d.set(style.rawValue, forKey: "style") } }
    /// Fallgeschwindigkeit, 0.3 … 2.0
    @Published var speed: Double { didSet { d.set(speed, forKey: "speed") } }
    /// Wind, −1 (nach links) … +1 (nach rechts)
    @Published var wind: Double { didSet { d.set(wind, forKey: "wind") } }
    @Published var behindWindows: Bool { didSet { d.set(behindWindows, forKey: "behindWindows") } }
    @Published var mouseBlow: Bool { didSet { d.set(mouseBlow, forKey: "mouseBlow") } }
    /// Flocken-Größe, 0.7 … 1.8
    @Published var flakeScale: Double { didSet { d.set(flakeScale, forKey: "flakeScale") } }
    /// Sturmböen: regelmäßig ein kräftiger Windstoß
    @Published var gusts: Bool { didSet { d.set(gusts, forKey: "gusts") } }

    // Schneehaufen
    @Published var pilesEnabled: Bool { didSet { d.set(pilesEnabled, forKey: "pilesEnabled") } }
    @Published var windowPiles: Bool { didSet { d.set(windowPiles, forKey: "windowPiles") } }
    /// Schnee am unteren Bildschirmrand und auf dem Dock
    @Published var groundPiles: Bool { didSet { d.set(groundPiles, forKey: "groundPiles") } }
    @Published var appPiles: Bool { didSet { d.set(appPiles, forKey: "appPiles") } }
    /// Ferne Flocken fliegen hinter Text und Eingabefeldern
    @Published var depthEffect: Bool { didSet { d.set(depthEffect, forKey: "depthEffect") } }
    @Published var thaw: Bool { didSet { d.set(thaw, forKey: "thaw") } }
    /// Maximale Haufenhöhe als Faktor, 0.5 … 1.8
    @Published var pileSize: Double { didSet { d.set(pileSize, forKey: "pileSize") } }

    // Lichterkette
    @Published var lightsEnabled: Bool { didSet { d.set(lightsEnabled, forKey: "lightsEnabled") } }
    /// 0 = oben, 1 = rundherum
    @Published var lightsAround: Bool { didSet { d.set(lightsAround, forKey: "lightsAround") } }
    @Published var bulbStyle: BulbStyle { didSet { d.set(bulbStyle.rawValue, forKey: "bulbStyle") } }
    @Published var lightPattern: LightPattern { didSet { d.set(lightPattern.rawValue, forKey: "lightPattern") } }
    @Published var lightColors: LightColors { didSet { d.set(lightColors.rawValue, forKey: "lightColors") } }
    /// Birnengröße 0.7 … 1.5
    @Published var bulbSize: Double { didSet { d.set(bulbSize, forKey: "bulbSize") } }

    /// Im Akkubetrieb oder Stromsparmodus mit 30 statt 60 Bildern pro Sekunde zeichnen
    @Published var saveBattery: Bool { didSet { d.set(saveBattery, forKey: "saveBattery") } }
    /// Lichterketten-Tempo, 0.3 … 3.0
    @Published var lightSpeed: Double { didSet { d.set(lightSpeed, forKey: "lightSpeed") } }

    // Laufzeit-Status (nicht gespeichert)
    @Published var axTrusted = false
    /// Wird erhöht, wenn alle Haufen abgeschüttelt werden sollen.
    @Published var shakeAllRequest = 0

    /// Stufe inkl. „Aus“: −1 = aus, sonst Intensity.rawValue
    var level: Int {
        get { snowEnabled ? intensity.rawValue : -1 }
        set {
            if newValue < 0 {
                snowEnabled = false
            } else {
                intensity = Intensity(rawValue: newValue) ?? .medium
                snowEnabled = true
            }
        }
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Flocke: Anmeldeobjekt-Fehler \(error)")
            }
        }
    }

    private init() {
        d.register(defaults: [
            "snowEnabled": true, "intensity": Intensity.medium.rawValue,
            "style": FlakeStyle.modern.rawValue, "speed": 1.0, "wind": 0.15,
            "behindWindows": false, "mouseBlow": true,
            "pilesEnabled": true, "windowPiles": true, "groundPiles": false, "appPiles": true,
            "thaw": true, "pileSize": 1.0, "depthEffect": true,
            "lightsEnabled": true, "lightsAround": false, "bulbStyle": 0, "lightPattern": 0, "lightColors": 0, "bulbSize": 0.8,
            "saveBattery": true,
            "flakeScale": 1.0, "gusts": false, "lightSpeed": 1.0,
        ])
        snowEnabled = d.bool(forKey: "snowEnabled")
        intensity = Intensity(rawValue: d.integer(forKey: "intensity")) ?? .medium
        style = FlakeStyle(rawValue: d.integer(forKey: "style")) ?? .modern
        speed = min(max(d.double(forKey: "speed"), 0.3), 2.0)
        wind = min(max(d.double(forKey: "wind"), -1), 1)
        behindWindows = d.bool(forKey: "behindWindows")
        mouseBlow = d.bool(forKey: "mouseBlow")
        pilesEnabled = d.bool(forKey: "pilesEnabled")
        windowPiles = d.bool(forKey: "windowPiles")
        groundPiles = d.bool(forKey: "groundPiles")
        appPiles = d.bool(forKey: "appPiles")
        depthEffect = d.bool(forKey: "depthEffect")
        thaw = d.bool(forKey: "thaw")
        pileSize = min(max(d.double(forKey: "pileSize"), 0.5), 1.8)
        lightsEnabled = d.bool(forKey: "lightsEnabled")
        lightsAround = d.bool(forKey: "lightsAround")
        bulbStyle = BulbStyle(rawValue: d.integer(forKey: "bulbStyle")) ?? .classic
        lightPattern = LightPattern(rawValue: d.integer(forKey: "lightPattern")) ?? .twinkle
        lightColors = LightColors(rawValue: d.integer(forKey: "lightColors")) ?? .multi
        bulbSize = min(max(d.double(forKey: "bulbSize"), 0.7), 1.5)
        saveBattery = d.bool(forKey: "saveBattery")
        flakeScale = min(max(d.double(forKey: "flakeScale"), 0.7), 1.8)
        gusts = d.bool(forKey: "gusts")
        lightSpeed = min(max(d.double(forKey: "lightSpeed"), 0.3), 3.0)
    }
}
