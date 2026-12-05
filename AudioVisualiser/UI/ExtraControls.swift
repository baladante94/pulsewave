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

        Picker("Screens", selection: $settings.borderOnAllScreens) {
            Text("All").tag(true)
            Text("Main").tag(false)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: .infinity, alignment: .leading)

        Toggle("Fade out when the music stops", isOn: $settings.borderFadesWhenQuiet)
            .toggleStyle(.switch)
    }
}

struct MacControls: View {
    let viewModel: VisualizerViewModel
    @ObservedObject private var settings = AppSettings.shared
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Divider()
        Text("ON YOUR MAC")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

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
        }

        Toggle("Step aside for full-screen apps", isOn: $settings.stepsAsideForFullScreen)
            .toggleStyle(.switch)
            .help("Hides the border and disc while a film or game fills the screen")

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
        .help("Saves a 4K picture to Pictures. Not available for Multiverse Jump.")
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
