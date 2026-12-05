import SwiftUI

/// Equatable so SwiftUI skips re-laying out these AppKit-bridged segmented Pickers when the
/// parent view re-renders for unrelated reasons (e.g. VisualizerView's 40Hz audio updates).
/// Only the values actually shown here participate in equality -- the bindings/renderers list
/// never change identity, so they're excluded.
struct ControlsPanel: View, Equatable {
    let sourceKind: AudioSourceKind
    let activeRendererID: String
    let colorTheme: ColorTheme
    let lastError: String?
    let isMenuBarEnabled: Bool
    let menuBarSize: MenuBarVisualizerSize
    let menuBarColorTheme: ColorTheme
    let isBorderEnabled: Bool
    let borderThickness: Double
    let borderStyle: BorderStyle
    let borderColors: String
    let isLyricsEnabled: Bool
    let lyricsOffset: Double
    let lyricsScript: LyricsScript
    let showsHeadings: Bool

    let renderers: [VisualizerRenderer]
    let sourceBinding: Binding<AudioSourceKind>
    let rendererBinding: Binding<String>
    let colorThemeBinding: Binding<ColorTheme>
    let menuBarEnabledBinding: Binding<Bool>
    let menuBarSizeBinding: Binding<MenuBarVisualizerSize>
    let menuBarColorThemeBinding: Binding<ColorTheme>
    let borderEnabledBinding: Binding<Bool>
    let borderThicknessBinding: Binding<Double>
    let borderStyleBinding: Binding<BorderStyle>
    let borderColorsBinding: Binding<String>
    let lyricsEnabledBinding: Binding<Bool>
    let lyricsOffsetBinding: Binding<Double>
    let lyricsScriptBinding: Binding<LyricsScript>

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sourceKind == rhs.sourceKind
            && lhs.activeRendererID == rhs.activeRendererID
            && lhs.colorTheme == rhs.colorTheme
            && lhs.lastError == rhs.lastError
            && lhs.isMenuBarEnabled == rhs.isMenuBarEnabled
            && lhs.menuBarSize == rhs.menuBarSize
            && lhs.menuBarColorTheme == rhs.menuBarColorTheme
            && lhs.isBorderEnabled == rhs.isBorderEnabled
            && lhs.borderThickness == rhs.borderThickness
            && lhs.borderStyle == rhs.borderStyle
            && lhs.borderColors == rhs.borderColors
            && lhs.isLyricsEnabled == rhs.isLyricsEnabled
            && lhs.lyricsOffset == rhs.lyricsOffset
            && lhs.lyricsScript == rhs.lyricsScript
            && lhs.showsHeadings == rhs.showsHeadings
    }

    var body: some View {
        Group {
            heading("Audio")

            Picker("Source", selection: sourceBinding) {
                ForEach(AudioSourceKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fillWidth()

            heading("Visualizer")

            Picker("Style", selection: rendererBinding) {
                ForEach(renderers, id: \.id) { renderer in
                    Text(renderer.displayName).tag(renderer.id)
                }
            }
            .pickerStyle(.menu)
            .fillWidth()

            Picker("Colors", selection: colorThemeBinding) {
                ForEach(ColorTheme.allCases) { theme in
                    Text(theme.displayName).tag(theme)
                }
            }
            .pickerStyle(.menu)
            .fillWidth()

            ShuffleControl()

            if let lastError {
                Text(lastError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            heading("Lyrics")

            Toggle("Lyrics mode", isOn: lyricsEnabledBinding)
                .toggleStyle(.switch)
                .help("Looks the song up on lrclib.net. Shortcut: L")

            if isLyricsEnabled {
                LyricStyleControl()

                Picker("Lyrics language", selection: lyricsScriptBinding) {
                    ForEach(LyricsScript.allCases) { script in
                        Text(script.displayName).tag(script)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fillWidth()
                .help("English shows the words in English letters, it does not translate them")

                HStack(spacing: 8) {
                    Slider(value: lyricsOffsetBinding, in: -3...3, step: 0.1) {
                        Text("Sync")
                    }
                    Text("\(lyricsOffset, specifier: "%+.1f") s")
                        .font(.caption)
                        .monospacedDigit()
                }
            .fillWidth()
            }

            heading("Screen border")

            Toggle("Screen border", isOn: borderEnabledBinding)
                .toggleStyle(.switch)

            if isBorderEnabled {
                HStack(spacing: 8) {
                    Slider(value: borderThicknessBinding, in: 1...10, step: 0.5) {
                        Text("Thickness")
                    }
                    Text("\(borderThickness, specifier: "%.1f") mm")
                        .font(.caption)
                        .monospacedDigit()
                }
            .fillWidth()

                Picker("Border Style", selection: borderStyleBinding) {
                    ForEach(BorderStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.menu)
                .fillWidth()

                // The popover would grow taller than a laptop screen with these in it.
                if showsHeadings { BorderExtraControls() }

                Picker("Border Colors", selection: borderColorsBinding) {
                    Text("Album Art").tag(VisualizerViewModel.albumColors)
                    Divider()
                    ForEach(ColorTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .fillWidth()
            }

            heading("Menu bar")

            Toggle("Show in menu bar", isOn: menuBarEnabledBinding)
                .toggleStyle(.switch)

            if isMenuBarEnabled {
                Picker("Menu Bar Size", selection: menuBarSizeBinding) {
                    ForEach(MenuBarVisualizerSize.allCases) { size in
                        Text(size.displayName).tag(size)
                    }
                }
                .pickerStyle(.segmented)
            .labelsHidden()
            .fillWidth()

                MenuBarStyleControl()

                Picker("Menu Bar Colors", selection: menuBarColorThemeBinding) {
                    ForEach(ColorTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }
                .pickerStyle(.menu)
                .fillWidth()
            }
        }
    }

    @ViewBuilder
    private func heading(_ title: String) -> some View {
        if showsHeadings {
            Divider()
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

private extension View {
    func fillWidth() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
    }
}
