import ServiceManagement
import SwiftUI

// Each of these watches the settings itself, so ControlsPanel's Equatable check can stay as it is.

struct ShuffleControl: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Toggle("New look every song", isOn: $settings.shufflesPerSong)
            .toggleStyle(.switch)
            .help("Picks another visualizer and lyric style when the song changes")
    }
}

struct LyricStyleControl: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Picker("Lyric style", selection: $settings.lyricStyle) {
            ForEach(LyricStyle.allCases) { style in
                Text(style.displayName).tag(style)
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MenuBarStyleControl: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Picker("Menu Bar Style", selection: $settings.menuBarStyle) {
            ForEach(MenuBarStyle.allCases) { style in
                Text(style.displayName).tag(style)
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BorderExtraControls: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: $settings.borderBrightness, in: 0.2...1) {
                Text("Brightness")
            }
            Text("\(Int((settings.borderBrightness * 100).rounded()))%")
                .font(.caption)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Toggle("Fade out when the music stops", isOn: $settings.borderFadesWhenQuiet)
            .toggleStyle(.switch)

        Toggle("Show over full-screen apps", isOn: $settings.borderShowsOverFullScreen)
            .toggleStyle(.switch)
            .help("Turn off to hide the border while a film, game or other app fills the screen")
    }
}

struct VisualDelayControl: View {
    @ObservedObject private var output = OutputDelay.shared

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: $output.seconds, in: 0...OutputDelay.longest) {
                Text("Delay")
            }
            Text("\(Int((output.seconds * 1000).rounded())) ms")
                .font(.caption)
                .monospacedDigit()
        }
        .fillWidth()
        HStack {
            Text(output.isAutomatic ? "\(output.deviceName), automatic" : output.deviceName)
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Spacer()
            if !output.isAutomatic {
                Button("Automatic") { output.useAutomatic() }
                    .controlSize(.small)
            }
        }
        Text("Slide right if the visuals move before you hear the beat, as on Bluetooth headphones. Each output keeps its own setting.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct MacControls: View {
    let viewModel: VisualizerViewModel
    @ObservedObject private var settings = AppSettings.shared
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Toggle("Mini disc in a corner", isOn: $settings.isDiscEnabled)
            .toggleStyle(.switch)
        if settings.isDiscEnabled {
            Picker("Corner", selection: $settings.discCorner) {
                ForEach(DiscCorner.allCases) { corner in
                    Text(corner.displayName).tag(corner)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)

            Toggle("Hide disc in full-screen apps", isOn: $settings.discStepsAsideForFullScreen)
                .toggleStyle(.switch)
        }

        Toggle("Shortcuts from any app", isOn: $settings.usesGlobalShortcuts)
            .toggleStyle(.switch)
        if settings.usesGlobalShortcuts {
            Text(HotKeys.summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        Toggle("Open at login", isOn: loginBinding)
            .toggleStyle(.switch)
        if let loginError {
            Text(loginError)
                .font(.caption)
                .foregroundStyle(.red)
        }

        Button("Save wallpaper of this look") {
            Snapshot.save(viewModel)
        }
        .help("Saves a 4K picture to Pictures. Not available for looks drawn on the GPU, such as Multiverse Jump or Halo Pass.")
    }

    private var loginBinding: Binding<Bool> {
        Binding(
            get: { opensAtLogin },
            set: { wanted in
                do {
                    if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    loginError = nil
                } catch {
                    loginError = "macOS refused: \(error.localizedDescription)"
                }
                opensAtLogin = SMAppService.mainApp.status == .enabled
            }
        )
    }
}
