import AppKit
import SwiftUI

/// Saves the current look as a 4K wallpaper in Pictures. The GPU-drawn Multiverse can't be captured this way.
@MainActor
enum Snapshot {
    static func save(_ viewModel: VisualizerViewModel) {
        let state = viewModel.smoothedResult
        let picture = Canvas { context, size in
            viewModel.activeRenderer.draw(context: &context, size: size, state: state, theme: viewModel.colorTheme)
        }
        .frame(width: 1920, height: 1080)
        .background(Color.black)
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: picture)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
              let folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let file = folder.appendingPathComponent("Pulsewave \(formatter.string(from: Date())).png")
        guard (try? data.write(to: file)) != nil else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }
}
