import SwiftUI

// MARK: - Circular score gauge
struct ScoreGauge: View {
    let title: String
    let value: Double?          // 0-100, nil = not measured
    let color: Color
    var size: CGFloat = 118

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 10)
                Circle().trim(from: 0, to: CGFloat((value ?? 0) / 100))
                    .stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.9), value: value)
                VStack(spacing: 0) {
                    Text(value.map { String(format: "%.0f", $0) } ?? "—")
                        .font(.system(size: 30, weight: .bold, design: .rounded)).foregroundColor(.white)
                    Text("/100").font(.system(size: 9)).foregroundColor(.phTextDim)
                }
            }
            .frame(width: size, height: size)
            Text(title).font(.system(size: 11, weight: .medium)).foregroundColor(.phTextMuted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Small labelled metric
struct MetricTile: View {
    let icon: String; let label: String; let value: String; let color: Color
    var body: some View {
        PHCard(padding: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: icon).font(.system(size: 14)).foregroundColor(color)
                Text(label).font(.system(size: 10)).foregroundColor(.phTextMuted)
                Text(value).font(.system(size: 17, weight: .bold, design: .rounded)).foregroundColor(.white)
                    .minimumScaleFactor(0.7).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Live noise bars (last 60 readings)
struct NoiseBarsView: View {
    let values: [Double]
    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                    let c = NoiseCategory.classify(v)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(c == .quiet ? Color.phGreen : c == .moderate ? Color.phAmber : Color.phRed)
                        .frame(height: max(2, geo.size.height * CGFloat(min(v, 80) / 80)))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

extension NoiseCategory {
    var color: Color { self == .quiet ? .phGreen : self == .moderate ? .phAmber : .phRed }
}

func scoreColor(_ v: Double) -> Color { v >= 75 ? .phGreen : v >= 50 ? .phAmber : .phRed }

struct DisclaimerBanner: View {
    let text: String
    var body: some View { InsightBanner(icon: "exclamationmark.shield.fill", text: text, color: .phAmber) }
}

// MARK: - Spinning refresh button (runs `action`, spins ~1.2 s)
struct RefreshButton: View {
    let action: () -> Void
    @State private var spinning = false
    var body: some View {
        Button {
            action()
            withAnimation(.linear(duration: 1.0)) { spinning = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { spinning = false }
        } label: {
            Image(systemName: "arrow.clockwise.circle.fill")
                .font(.system(size: 24))
                .foregroundColor(spinning ? .phBlue : .phTextDim)
                .rotationEffect(.degrees(spinning ? 360 : 0))
        }
        .accessibilityLabel("Refresh")
    }
}

struct ScreenHeader: View {
    let title: String; let subtitle: String; let live: Bool
    var onRefresh: (() -> Void)? = nil
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(.white)
                HStack(spacing: 6) {
                    if live { Circle().fill(Color.phGreen).frame(width: 6, height: 6) }
                    Text(subtitle).font(.system(size: 12)).foregroundColor(.phTextMuted)
                }
            }
            Spacer()
            if let r = onRefresh { RefreshButton(action: r).padding(.top, 4) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 16)
    }
}
