import SwiftUI

struct MenuView: View {
    @ObservedObject private var s = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "snowflake")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.gradient))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Flocke").font(.headline)
                    Text("Ein bisschen Winter, überall.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: $s.snowEnabled).toggleStyle(.switch).labelsHidden()
            }

            if !s.axTrusted && (s.appPiles || s.depthEffect) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Für Schnee auf Eingabefeldern und hinter Text braucht Flocke die Bedienungshilfen-Freigabe.")
                            .font(.caption).fixedSize(horizontal: false, vertical: true)
                        Button("Freigeben …") { AXScanner.shared.requestAccess() }
                            .controlSize(.small)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
            }

            VStack(alignment: .leading, spacing: 12) {
                row("Menge") {
                    Picker("", selection: Binding(get: { s.level }, set: { s.level = $0 })) {
                        Text("Aus").tag(-1)
                        ForEach(Intensity.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                }
                row("Flocken") {
                    Picker("", selection: $s.style) {
                        ForEach(FlakeStyle.allCases) { Text($0.label).tag($0) }
                    }
                }
                row("Tempo") {
                    Slider(value: $s.speed, in: 0.3...2.0)
                }
                row("Wind") {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.left").font(.caption2).foregroundStyle(.secondary)
                        Slider(value: $s.wind, in: -1...1)
                        Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Divider()
                Toggle("Schnee bleibt liegen", isOn: $s.pilesEnabled)
                Toggle("Lichterkette", isOn: $s.lightsEnabled)
                Toggle("Maus pustet Schnee weg", isOn: $s.mouseBlow)
            }
            .pickerStyle(.segmented)
            .toggleStyle(.switch)
            .controlSize(.small)

            Divider()
            HStack {
                Button {
                    SettingsPanelController.shared.show()
                } label: {
                    Label("Alle Einstellungen  ⌃⌥⌘S", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                Spacer()
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label("Beenden", systemImage: "power")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private func row<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        HStack {
            Text(title).frame(width: 58, alignment: .leading)
            content().labelsHidden()
        }
    }
}
