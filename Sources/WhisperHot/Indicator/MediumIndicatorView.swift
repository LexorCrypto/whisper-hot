import SwiftUI

struct MediumIndicatorView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var viewModel: IndicatorViewModel

    private let barCount = 20
    private let panelHeight: CGFloat = 46
    private let waveWidth: CGFloat = 104

    private let accent = Color(red: 0.039, green: 0.518, blue: 1.0)
    private let violet = Color(red: 0.749, green: 0.353, blue: 0.949)

    private let glassShape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: viewModel.mode == .transcribing ? "hourglass" : "mic.fill")
                .foregroundStyle(viewModel.mode == .transcribing ? Color.orange : Color.red)
            VStack(alignment: .leading, spacing: 1) {
                Text(viewModel.statusLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
                if viewModel.mode == .recording {
                    Canvas { context, size in drawRecording(context: context, size: size) }
                        .frame(height: 10)
                }
            }
            .frame(width: waveWidth, alignment: .leading)

            Text(viewModel.elapsedLabel)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(.white.opacity(0.85))

            if let destination = viewModel.destination {
                HStack(spacing: 4) {
                    Text("→")
                        .foregroundColor(.white.opacity(0.45))
                    Text(destination)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundColor(.white.opacity(0.7))
                }
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .frame(maxWidth: 120, alignment: .leading)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(height: panelHeight)
        .background(glassShape.fill(Color.black.opacity(0.55)))
        .background(.ultraThinMaterial, in: glassShape)
        .overlay(glassShape.strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(viewModel.statusLabel)
        .accessibilityValue([viewModel.elapsedLabel, viewModel.destination].compactMap { $0 }.joined(separator: ", "))
    }

    private func drawRecording(context: GraphicsContext, size: CGSize) {
        let barSpacing: CGFloat = 2.5
        let totalSpacing = barSpacing * CGFloat(barCount - 1)
        let barWidth = max((size.width - totalSpacing) / CGFloat(barCount), 1.5)
        let maxBarHeight = size.height
        let midY = size.height / 2

        let level = CGFloat(viewModel.level)
        let speed = 6.0
        let offset = 0.4

        for i in 0..<barCount {
            let phase = (reduceMotion ? 0 : viewModel.elapsed * speed) + Double(i) * offset
            let wave = sin(phase) * 0.35 + 0.65
            let h = max(level * CGFloat(wave), 0.08) * maxBarHeight
            let x = CGFloat(i) * (barWidth + barSpacing)
            let y = midY - h / 2
            let rect = CGRect(x: x, y: y, width: barWidth, height: h)

            context.fill(
                Path(roundedRect: rect, cornerRadius: barWidth / 2),
                with: .linearGradient(
                    Gradient(colors: [accent, violet]),
                    startPoint: CGPoint(x: rect.midX, y: 0),
                    endPoint: CGPoint(x: rect.midX, y: size.height)
                )
            )
        }
    }
}
