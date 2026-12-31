import SwiftUI

struct DisplaysTab: View {
    let viewModel: VisualizerViewModel
    @ObservedObject var tick: SettingsTick
    @ObservedObject private var settings = AppSettings.shared
    @State private var screens = NSScreen.screens

    var body: some View {
        DisplayShowButton()
        Text("Choose what each screen shows, then start. F or Esc comes back.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        card(title: "This window") {
            Picker("Shows", selection: viewModel.binding(\.isLyricsEnabled)) {
                Text("Visualizer").tag(false)
                Text("Lyrics").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }

        ForEach(screens, id: \.displayKey) { screen in
            let key = screen.displayKey
            card(title: screen == screens.first ? "\(screen.localizedName) (main)" : screen.localizedName) {
                Picker("Shows", selection: roleBinding(key)) {
                    ForEach(DisplayRole.allCases) { role in
                        Text(role.displayName).tag(role)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if settings.role(of: key) == .visualizer {
                    MenuPicker(title: "Look", selection: lookBinding(key), options: [("Same as Look tab", ""), nil] + viewModel.availableRenderers.map { ($0.displayName, $0.id) })
                }

                if viewModel.isBorderEnabled {
                    Toggle("Screen border", isOn: borderBinding(key))
                        .toggleStyle(.checkbox)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }

        SectionTitle("Screen border")
        Toggle("Run a border around the screens", isOn: viewModel.binding(\.isBorderEnabled))
            .toggleStyle(.switch)

        if viewModel.isBorderEnabled {
            MenuPicker(title: "Border Style", selection: viewModel.binding(\.borderStyle), options: BorderStyle.allCases.map { ($0.displayName, $0) })
            .fillWidth()

            HStack(spacing: 8) {
                Slider(value: viewModel.binding(\.borderThickness), in: 1...10, step: 0.5) {
                    Text("Thickness")
                }
                Text("\(viewModel.borderThickness, specifier: "%.1f") mm")
                    .font(.caption)
                    .monospacedDigit()
            }
            .fillWidth()

            MenuPicker(title: "Border Colors", selection: viewModel.binding(\.borderColors), options: [("Album Art", VisualizerViewModel.albumColors), nil] + ColorTheme.allCases.map { ($0.displayName, $0.rawValue) })
            .fillWidth()

            BorderExtraControls()
        }
    }

    private func card<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.callout.weight(.semibold))
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private func roleBinding(_ key: String) -> Binding<DisplayRole> {
        Binding(
            get: { settings.role(of: key) },
            set: { settings.displayRoles[key] = $0 == .free ? nil : $0.rawValue }
        )
    }

    private func lookBinding(_ key: String) -> Binding<String> {
        Binding(
            get: { settings.displayLooks[key] ?? "" },
            set: { settings.displayLooks[key] = $0.isEmpty ? nil : $0 }
        )
    }

    private func borderBinding(_ key: String) -> Binding<Bool> {
        Binding(
            get: { !settings.borderHiddenDisplays.contains(key) },
            set: { shown in
                if shown { settings.borderHiddenDisplays.remove(key) } else { settings.borderHiddenDisplays.insert(key) }
            }
        )
    }
}

struct DisplayShowButton: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Button(settings.isShowRunning ? "Stop showing on displays" : "Start on displays") {
            settings.isShowRunning.toggle()
        }
        .disabled(!settings.isShowRunning && !settings.hasAssignedDisplay)
        .frame(maxWidth: .infinity)
    }
}
