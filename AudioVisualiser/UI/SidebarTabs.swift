import SwiftUI

struct SectionTitle: View {
    let text: String
    var showsDivider = true

    init(_ text: String, divider: Bool = true) {
        self.text = text
        showsDivider = divider
    }

    var body: some View {
        if showsDivider { Divider() }
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

extension View {
    func fillWidth() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MusicTab: View {
    let viewModel: VisualizerViewModel
    @ObservedObject var tick: SettingsTick
    @ObservedObject var audioSourceManager: AudioSourceManager
    @ObservedObject var nowPlaying: NowPlayingManager

    var body: some View {
        NowPlayingView(manager: nowPlaying)

        SectionTitle("Listen to", divider: false)
        Picker("Source", selection: sourceBinding) {
            ForEach(AudioSourceKind.allCases) { kind in
                Text(kind.displayName).tag(kind)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fillWidth()
        Text("System Audio hears whatever your Mac plays. Microphone hears the room.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        if let error = audioSourceManager.lastError {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
            if audioSourceManager.needsMicrophoneAccess {
                Button("Open Microphone Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                }
            }
        }

        if audioSourceManager.currentKind == .systemAudio {
            SectionTitle("Visual sync")
            VisualDelayControl()
        }

        SectionTitle("Lyric sync")
        HStack(spacing: 8) {
            Slider(value: viewModel.binding(\.lyricsOffset), in: -3...3, step: 0.1) {
                Text("Sync")
            }
            Text("\(viewModel.lyricsOffset, specifier: "%+.1f") s")
                .font(.caption)
                .monospacedDigit()
        }
        .fillWidth()
        Text("Slide if the words arrive early or late, for example on slow headphones.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var sourceBinding: Binding<AudioSourceKind> {
        Binding(
            get: { audioSourceManager.currentKind },
            set: { newValue in Task { await audioSourceManager.switchTo(newValue) } }
        )
    }
}

struct LookTab: View {
    let viewModel: VisualizerViewModel
    @ObservedObject var tick: SettingsTick
    @AppStorage(PalacePalette.key) private var palaceColors = PalacePalette.everChanging

    var body: some View {
        SectionTitle("Visualizer", divider: false)
        Picker("Style", selection: Binding(get: { viewModel.activeRenderer.id }, set: { viewModel.selectRenderer(id: $0) })) {
            ForEach(viewModel.availableRenderers, id: \.id) { renderer in
                Text(renderer.displayName).tag(renderer.id)
            }
        }
        .pickerStyle(.menu)
        .fillWidth()

        Picker("Colors", selection: viewModel.binding(\.colorTheme)) {
            ForEach(ColorTheme.allCases) { theme in
                Text(theme.displayName).tag(theme)
            }
        }
        .pickerStyle(.menu)
        .fillWidth()

        if viewModel.activeRenderer.id == "shiftingpalace" || AppSettings.shared.displayLooks.values.contains("shiftingpalace") {
            Picker("Palace colors", selection: $palaceColors) {
                ForEach(PalacePalette.allCases) { palette in
                    Text(palette.displayName).tag(palette)
                }
            }
            .pickerStyle(.menu)
            .fillWidth()
            .help("Ever-Changing brings new colors each time the palace turns")
        }

        ShuffleControl()

        SectionTitle("Lyrics")
        LyricStyleControl()

        Picker("Lyrics language", selection: viewModel.binding(\.lyricsScript)) {
            ForEach(LyricsScript.allCases) { script in
                Text(script.displayName).tag(script)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fillWidth()
        .help("English shows the words in English letters, it does not translate them")

        Text("Lyrics come from lrclib.net. Pick which screens show them in Displays.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct MacTab: View {
    let viewModel: VisualizerViewModel
    @ObservedObject var menuBarController: MenuBarController

    var body: some View {
        SectionTitle("Menu bar", divider: false)
        Toggle("Show in menu bar", isOn: $menuBarController.isEnabled)
            .toggleStyle(.switch)

        if menuBarController.isEnabled {
            Picker("Menu Bar Size", selection: $menuBarController.size) {
                ForEach(MenuBarVisualizerSize.allCases) { size in
                    Text(size.displayName).tag(size)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fillWidth()

            MenuBarStyleControl()

            Picker("Menu Bar Colors", selection: $menuBarController.colorTheme) {
                ForEach(ColorTheme.allCases) { theme in
                    Text(theme.displayName).tag(theme)
                }
            }
            .pickerStyle(.menu)
            .fillWidth()
        } else {
            Text("A small icon still appears while this window is closed, so you can open Pulsewave again.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        SectionTitle("On your Mac")
        MacControls(viewModel: viewModel)
    }
}

struct AboutTab: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 52, height: 52)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Pulsewave")
                    .font(.title3.weight(.semibold))
                Text("Version \(Updater.shared.version)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }

        SectionTitle("Updates")
        UpdateControls()

        SectionTitle("Made by Dante")
        note("Pulsewave is one of the free apps I make for the Mac and for ERPNext. See the others on my site.")
        link("madebydante.app", "globe", "https://madebydante.app")
        link("Source code on GitHub", "chevron.left.forwardslash.chevron.right", "https://github.com/baladante94/pulsewave")
        link("support@madebydante.app", "envelope", "mailto:support@madebydante.app?subject=Pulsewave%20\(Updater.shared.version)")

        SectionTitle("Support")
        note("If you enjoy Pulsewave, you can chip in to keep it updated. It's optional and doesn't unlock anything.")
        link("Support on Ko-fi", "cup.and.saucer", "https://ko-fi.com/madebydante")
        link("Pay by UPI (India)", "qrcode", "https://madebydante.app/#support")
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func link(_ title: String, _ symbol: String, _ address: String) -> some View {
        Link(destination: URL(string: address)!) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 22)
                Text(title)
            }
        }
        .pointerStyle(.link)
    }
}

struct UpdateControls: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        Toggle("Check once a day", isOn: $updater.checksAutomatically)
            .toggleStyle(.switch)
        Toggle("Install updates automatically", isOn: $updater.installsAutomatically)
            .toggleStyle(.switch)
            .disabled(!updater.checksAutomatically)
        Button("Check Now") { updater.check() }
    }
}
