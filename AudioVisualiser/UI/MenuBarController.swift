import AppKit
import SwiftUI

enum MenuBarVisualizerSize: String, CaseIterable, Identifiable, Equatable {
    case compact
    case wide

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .compact: return "Compact"
        case .wide: return "Wide"
        }
    }

    var statusItemLength: CGFloat {
        switch self {
        case .compact: return NSStatusItem.squareLength
        case .wide: return 180
        }
    }

    var barCount: Int {
        switch self {
        case .compact: return 6
        case .wide: return 28
        }
    }
}

@MainActor
final class MenuBarController: NSObject, ObservableObject {
    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "menuBarVisualizerEnabled")
            updateStatusItemVisibility()
        }
    }

    @Published var size: MenuBarVisualizerSize {
        didSet {
            UserDefaults.standard.set(size.rawValue, forKey: "menuBarVisualizerSize")
            guard isEnabled else { return }
            statusItem?.length = size.statusItemLength
            updateStatusIcon()
        }
    }

    @Published var colorTheme: ColorTheme {
        didSet {
            UserDefaults.standard.set(colorTheme.rawValue, forKey: "menuBarColorTheme")
            if isEnabled { updateStatusIcon() }
        }
    }

    /// With the window closed there is no Dock icon either, so something has to show the app is still running.
    var isMainWindowOpen = true {
        didSet { if isMainWindowOpen != oldValue { updateStatusItemVisibility() } }
    }

    private let viewModel: VisualizerViewModel
    private let audioSourceManager: AudioSourceManager
    private let nowPlayingManager: NowPlayingManager
    private let onOpenFullScreen: () -> Void
    private let onOpenMainWindow: () -> Void

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var iconTimer: Timer?
    private let caps = PeakCaps()

    init(
        viewModel: VisualizerViewModel,
        audioSourceManager: AudioSourceManager,
        nowPlayingManager: NowPlayingManager,
        onOpenFullScreen: @escaping () -> Void,
        onOpenMainWindow: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.audioSourceManager = audioSourceManager
        self.nowPlayingManager = nowPlayingManager
        self.onOpenFullScreen = onOpenFullScreen
        self.onOpenMainWindow = onOpenMainWindow
        self.isEnabled = (UserDefaults.standard.object(forKey: "menuBarVisualizerEnabled") as? Bool) ?? true
        let storedSize = UserDefaults.standard.string(forKey: "menuBarVisualizerSize")
        self.size = MenuBarVisualizerSize(rawValue: storedSize ?? "") ?? .wide
        let storedColorTheme = UserDefaults.standard.string(forKey: "menuBarColorTheme")
        self.colorTheme = ColorTheme(rawValue: storedColorTheme ?? "") ?? .spectrum
        super.init()
        updateStatusItemVisibility()
    }

    func openFullScreenAndClosePopover() {
        popover?.performClose(nil)
        onOpenFullScreen()
    }

    func toggleDisplayShowAndClosePopover() {
        popover?.performClose(nil)
        AppSettings.shared.isShowRunning.toggle()
    }

    func showMainWindow() {
        popover?.performClose(nil)
        onOpenMainWindow()
    }

    private func updateStatusItemVisibility() {
        stopIconTimer()
        if isEnabled || !isMainWindowOpen {
            let item = statusItem ?? makeStatusItem()
            statusItem = item
            item.length = isEnabled ? size.statusItemLength : NSStatusItem.squareLength
            item.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Pulsewave")
            if isEnabled { startIconTimer() }
        } else {
            if let statusItem {
                NSStatusBar.system.removeStatusItem(statusItem)
            }
            statusItem = nil
            popover?.performClose(nil)
        }
    }

    private func makeStatusItem() -> NSStatusItem {
        // macOS tucks new icons away once the menu bar is full, and a hidden one can't bring the window back.
        if !isEnabled { UserDefaults.standard.register(defaults: ["NSStatusItem Preferred Position Item-0": 420]) }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.imagePosition = .imageOnly
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.toolTip = "Pulsewave"
        return item
    }

    private func startIconTimer() {
        iconTimer?.invalidate()
        iconTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.viewModel.isAsleep else { return }
                self.updateStatusIcon()
            }
        }
        updateStatusIcon()
    }

    private func stopIconTimer() {
        iconTimer?.invalidate()
        iconTimer = nil
    }

    private func updateStatusIcon() {
        statusItem?.button?.image = renderStatusIcon()
    }

    private func renderStatusIcon() -> NSImage {
        let bands = viewModel.smoothedResult.spectrumBands
        let barCount = min(size.barCount, bands.count)
        let width = size.statusItemLength
        let height: CGFloat = 18
        let spacing: CGFloat = size == .wide ? 2 : 1.5
        let barWidth = size == .wide ? max(2, (width - spacing * CGFloat(barCount - 1)) / CGFloat(barCount)) : 2

        let colorTheme = colorTheme
        let showsPeaks = AppSettings.shared.menuBarStyle == .peakBars
        let peaks = caps.advance(to: Array(bands.prefix(barCount)))
        // Peak bars keep a little headroom for the dash.
        let reach = showsPeaks ? height - 3 : height
        let content = HStack(alignment: .bottom, spacing: spacing) {
            ForEach(0..<max(barCount, 1), id: \.self) { index in
                let color = colorTheme.color(forIndex: index, count: barCount)
                let bar = barCount > 0 ? max(1.5, min(reach, CGFloat(bands[index]) * reach)) : 1.5
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 0.5)
                        .fill(color)
                        .frame(width: barWidth, height: bar)
                    if showsPeaks, index < peaks.count {
                        Rectangle()
                            .fill(color)
                            .frame(width: barWidth, height: 1.5)
                            .offset(y: -(max(bar, min(reach, CGFloat(peaks[index]) * reach)) + 1))
                    }
                }
                .frame(width: barWidth, height: height, alignment: .bottom)
            }
        }
        .frame(width: width, height: height, alignment: .bottom)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        let image = renderer.nsImage ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: nil) ?? NSImage()
        image.isTemplate = colorTheme.isTemplate
        return image
    }

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        guard let button = statusItem?.button else { return }
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Pulsewave", action: #selector(quit), keyEquivalent: "q")
            .target = self
        statusItem?.menu = menu
        button.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }

        let activePopover = popover ?? {
            let created = NSPopover()
            created.behavior = .transient
            popover = created
            return created
        }()

        let content = NSHostingController(
            rootView: PopoverContentView(
                menuBarController: self,
                nowPlayingManager: nowPlayingManager
            )
        )
        // The panel grows and shrinks with the options that are switched on.
        content.sizingOptions = .preferredContentSize
        activePopover.contentViewController = content
        activePopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }
}
