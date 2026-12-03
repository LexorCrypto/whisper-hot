import SwiftUI

/// Most minimal recording indicator style: a compact dark-glass capsule with
/// a pulsing status dot, a tiny 5-bar gradient waveform that echoes the
/// 5-bar app logo, a small mm:ss timer, and the paste destination.
///
///  ┌────────────────────────────┐
///  │  🔴 ▁▃▅▃▁ 00:04 → Hermes    │
///  └────────────────────────────┘
struct MinimalIndicatorView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var viewModel: IndicatorViewModel

    private let barCount = 5

    private let accent = Color(red: 0.039, green: 0.518, blue: 1.0)
    private let violet = Color(red: 0.749, green: 0.353, blue: 0.949)

    private let shape = Capsule(style: .continuous)

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: viewModel.mode == .transcribing ? "hourglass" : "mic.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(viewModel.mode == .transcribing ? Color.orange : Color.red)
            if viewModel.mode == .transcribing {
                Text(L10n.hudWorking)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white)
                    .frame(width: 65)
            } else {
                Canvas { context, size in drawBars(context: context, size: size) }
                    .frame(width: 65, height: 16)
            }

            Text(viewModel.elapsedLabel)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(.white.opacity(0.85))

            if let destination = viewModel.destination {
                HStack(spacing: 3) {
                    Text("→")
                        .foregroundColor(.white.opacity(0.4))
                    Text(destination)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundColor(.white.opacity(0.6))
                }
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .frame(maxWidth: 96, alignment: .leading)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .frame(height: 30)
        .background(
            shape.fill(Color.black.opacity(0.55))
        )
        .background(.ultraThinMaterial, in: shape)
        .overlay(
            shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(viewModel.statusLabel)
        .accessibilityValue([viewModel.elapsedLabel, viewModel.destination].compactMap { $0 }.joined(separator: ", "))
    }

    private func drawBars(context: GraphicsContext, size: CGSize) {
        let barSpacing: CGFloat = 3
        let totalSpacing = barSpacing * CGFloat(barCount - 1)
        let barWidth = max((size.width - totalSpacing) / CGFloat(barCount), 1)
        let maxBarHeight = size.height
        let midY = size.height / 2
        let level = CGFloat(min(max(viewModel.rms * 5, 0), 1))
        let phase = reduceMotion ? 0 : viewModel.elapsed * 3.5
        for i in 0..<barCount {
            let wave = sin(phase + Double(i) * 0.55) * 0.5 + 0.5
            let heightFrac = max(level * CGFloat(wave), 0.08)
            let h = heightFrac * maxBarHeight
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
