import Combine
import SwiftUI

enum SidebarTab: String, CaseIterable, Identifiable {
    case music = "Music", look = "Look", displays = "Displays", mac = "Mac", about = "About"

    var id: String { rawValue }
}

/// Fires when any saved look setting changes, but not for the audio itself, so the tabs can stay still while music plays.
@MainActor
final class SettingsTick: ObservableObject {
    private var subscriptions: Set<AnyCancellable> = []

    init(_ viewModel: VisualizerViewModel) {
        let changes: [AnyPublisher<Void, Never>] = [
            viewModel.$activeRenderer.map { _ in }.eraseToAnyPublisher(),
            viewModel.$colorTheme.map { _ in }.eraseToAnyPublisher(),
            viewModel.$isBorderEnabled.map { _ in }.eraseToAnyPublisher(),
            viewModel.$borderThickness.map { _ in }.eraseToAnyPublisher(),
            viewModel.$borderStyle.map { _ in }.eraseToAnyPublisher(),
            viewModel.$borderColors.map { _ in }.eraseToAnyPublisher(),
            viewModel.$isLyricsEnabled.map { _ in }.eraseToAnyPublisher(),
            viewModel.$lyricsScript.map { _ in }.eraseToAnyPublisher(),
            viewModel.$lyricsOffset.map { _ in }.eraseToAnyPublisher()
        ]
        Publishers.MergeMany(changes)
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &subscriptions)
    }
}

extension VisualizerViewModel {
    func binding<Value>(_ path: ReferenceWritableKeyPath<VisualizerViewModel, Value>) -> Binding<Value> {
        Binding(get: { self[keyPath: path] }, set: { self[keyPath: path] = $0 })
    }
}

struct SidebarView: View {
    static let width: CGFloat = 330

    let viewModel: VisualizerViewModel
    let audioSourceManager: AudioSourceManager
    let menuBarController: MenuBarController
    let nowPlayingManager: NowPlayingManager

    @StateObject private var tick: SettingsTick
    @AppStorage("sidebarTab") private var tab = SidebarTab.music

    init(viewModel: VisualizerViewModel, audioSourceManager: AudioSourceManager, menuBarController: MenuBarController, nowPlayingManager: NowPlayingManager) {
        self.viewModel = viewModel
        self.audioSourceManager = audioSourceManager
        self.menuBarController = menuBarController
        self.nowPlayingManager = nowPlayingManager
        _tick = StateObject(wrappedValue: SettingsTick(viewModel))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Controls")
                    .font(.headline)
                Spacer()
                SidebarToggle(isOpen: true, action: viewModel.toggleSidebar)
            }
            .padding([.horizontal, .top], 14)
            .padding(.bottom, 10)

            Picker("Section", selection: $tab) {
                ForEach(SidebarTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    switch tab {
                    case .music:
                        MusicTab(viewModel: viewModel, tick: tick, audioSourceManager: audioSourceManager, nowPlaying: nowPlayingManager)
                    case .look:
                        LookTab(viewModel: viewModel, tick: tick)
                    case .displays:
                        DisplaysTab(viewModel: viewModel, tick: tick)
                    case .mac:
                        MacTab(viewModel: viewModel, menuBarController: menuBarController)
                    case .about:
                        AboutTab()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }

            Divider()
            Text("S sidebar  ·  L lyrics  ·  F full screen  ·  Space play")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .frame(width: Self.width)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct SidebarToggle: View {
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOpen ? "Hide controls (S)" : "Show controls (S)")
        .accessibilityLabel(isOpen ? "Hide controls" : "Show controls")
    }
}
