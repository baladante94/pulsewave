import SwiftUI

final class SpectrumBarsRenderer: VisualizerRenderer {
    let id: String
    let displayName: String
    private let showsPeaks: Bool

    private let barSpacing: CGFloat = 4
    private let caps = PeakCaps()

    init(showsPeaks: Bool = false) {
        self.showsPeaks = showsPeaks
        id = showsPeaks ? "peak-bars" : "spectrum-bars"
        displayName = showsPeaks ? "Peak Bars" : "Spectrum Bars"
    }

    func draw(context: inout GraphicsContext, size: CGSize, state: AnalysisResult, theme: ColorTheme) {
        drawBars(context: &context, size: size, bands: state.spectrumBands, theme: theme)
    }

    private func drawBars(context: inout GraphicsContext, size: CGSize, bands: [Float], theme: ColorTheme) {
        guard !bands.isEmpty else { return }
        let barCount = CGFloat(bands.count)
        let totalSpacing = barSpacing * (barCount - 1)
        let barWidth = max(2, (size.width - totalSpacing) / barCount)

        let peaks = caps.advance(to: bands)
        let capHeight = max(3, min(7, size.height * 0.009))
        let reach = size.height * 0.95 - (showsPeaks ? capHeight * 2 : 0)

        for (index, value) in bands.enumerated() {
            let barHeight = max(2, min(reach, CGFloat(value) * reach))
            let x = CGFloat(index) * (barWidth + barSpacing)
            let rect = CGRect(x: x, y: size.height - barHeight, width: barWidth, height: barHeight)
            let color = theme.color(forIndex: index, count: bands.count)
            context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 3), with: .color(color))

            guard showsPeaks else { continue }
            let lift = max(barHeight, min(reach, CGFloat(peaks[index]) * reach))
            let cap = CGRect(x: x, y: size.height - lift - capHeight * 2, width: barWidth, height: capHeight)
            context.fill(Path(roundedRect: cap, cornerRadius: capHeight / 3), with: .color(color))
        }
    }
}
