import SwiftUI

// MARK: - Colors
extension Color {
    static let phNavy      = Color(hex: "#080c18")
    static let phNavyDeep  = Color(hex: "#0a0e1a")
    static let phBlue      = Color(hex: "#0070e0")
    static let phBlueDark  = Color(hex: "#0055b0")
    static let phTeal      = Color(hex: "#00c6a2")
    static let phGreen     = Color(hex: "#00c88a")
    static let phAmber     = Color(hex: "#f5a623")
    static let phRed       = Color(hex: "#ff5252")
    static let phPurple    = Color(hex: "#6c80ff")
    static let phCardBG    = Color.white.opacity(0.04)
    static let phCardBorder = Color.white.opacity(0.09)
    static let phTextMuted = Color(hex: "#b4c8ff").opacity(0.55)
    static let phTextDim   = Color(hex: "#b4c8ff").opacity(0.35)

    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:  (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:  (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:  (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default: (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(.sRGB, red: Double(r)/255, green: Double(g)/255, blue: Double(b)/255, opacity: Double(a)/255)
    }
}

extension LinearGradient {
    static let phPrimary = LinearGradient(colors: [.phBlue, .phTeal], startPoint: .leading, endPoint: .trailing)
    static let phPrimaryDiag = LinearGradient(colors: [.phBlue, .phTeal], startPoint: .topLeading, endPoint: .bottomTrailing)
}

// MARK: - PHCard
struct PHCard<Content: View>: View {
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 16
    let content: Content
    init(padding: CGFloat = 16, cornerRadius: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.padding = padding; self.cornerRadius = cornerRadius; self.content = content()
    }
    var body: some View {
        content
            .padding(padding)
            .background(Color.phCardBG)
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(Color.phCardBorder, lineWidth: 0.5))
            .cornerRadius(cornerRadius)
    }
}

// MARK: - PHPrimaryButton
struct PHPrimaryButton: View {
    let title: String; let action: () -> Void; var isLoading = false
    var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading { ProgressView().tint(.white) }
                else { Text(title).font(.system(size: 16, weight: .semibold)).foregroundColor(.white) }
            }
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(LinearGradient.phPrimary).cornerRadius(14)
        }
    }
}

// MARK: - PHTextField
struct PHTextField: View {
    let placeholder: String; let icon: String
    @Binding var text: String; var isSecure = false
    @State private var showPass = false
    private var isEmail: Bool { placeholder.lowercased().contains("email") }
    private var isOTP: Bool { placeholder.lowercased().contains("otp") }
    private var isName: Bool { placeholder.lowercased().contains("name") }
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 16)).foregroundColor(.phTextMuted).frame(width: 20)
            if isSecure && !showPass {
                SecureField(placeholder, text: $text).font(.system(size: 15)).foregroundColor(.white).tint(.phBlue)
            } else {
                TextField(placeholder, text: $text).font(.system(size: 15)).foregroundColor(.white).tint(.phBlue)
                    .textInputAutocapitalization(isName ? .words : .never)
                    .autocorrectionDisabled(!isName)
                    .keyboardType(isEmail ? .emailAddress : isOTP ? .numberPad : .default)
            }
            if isSecure {
                Button(action: { showPass.toggle() }) {
                    Image(systemName: showPass ? "eye.slash" : "eye").font(.system(size: 15)).foregroundColor(.phTextMuted)
                }
            }
        }
        .padding(.horizontal, 16).frame(height: 52)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.phCardBorder, lineWidth: 0.5))
        .cornerRadius(14)
    }
}

// MARK: - PHLogoView
struct PHLogoView: View {
    var size: CGFloat = 80
    var body: some View {
        ZStack {
            Circle().stroke(Color.phBlue.opacity(0.3), lineWidth: 1.5).frame(width: size, height: size)
            Circle().fill(LinearGradient.phPrimaryDiag).frame(width: size * 0.75, height: size * 0.75)
            Image(systemName: "heart.fill").font(.system(size: size * 0.3)).foregroundColor(.white)
        }
    }
}

// MARK: - SectionLabel
struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold)).tracking(1.2)
            .foregroundColor(.phTextDim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
    }
}

// MARK: - Live Wave Shape
struct SineWaveShape: Shape {
    var phase: CGFloat; var amplitude: CGFloat
    var animatableData: CGFloat { get { phase } set { phase = newValue } }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height, mid = h / 2
        p.move(to: CGPoint(x: 0, y: mid))
        for x in stride(from: CGFloat(0), through: w, by: 1) {
            let y = mid + amplitude * sin((x / w) * .pi * 4 + phase)
            p.addLine(to: CGPoint(x: x, y: y))
        }
        return p
    }
}

struct SineWaveFill: Shape {
    var phase: CGFloat; var amplitude: CGFloat
    var animatableData: CGFloat { get { phase } set { phase = newValue } }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height, mid = h / 2
        p.move(to: CGPoint(x: 0, y: mid))
        for x in stride(from: CGFloat(0), through: w, by: 1) {
            let y = mid + amplitude * sin((x / w) * .pi * 4 + phase)
            p.addLine(to: CGPoint(x: x, y: y))
        }
        p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.closeSubpath()
        return p
    }
}

// MARK: - Real-time Accelerometer Wave from buffer
struct AccelerometerWaveView: View {
    let buffer: [Double]
    var color: Color = .phBlue

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let midY = h / 2
            let xStep = w / CGFloat(max(buffer.count - 1, 1))
            let maxAmp = max(buffer.map { abs($0) }.max() ?? 0.5, 0.3)

            ZStack {
                // Fill
                Path { path in
                    guard buffer.count > 1 else { return }
                    path.move(to: CGPoint(x: 0, y: midY))
                    for (i, val) in buffer.enumerated() {
                        let x = xStep * CGFloat(i)
                        let y = midY - CGFloat(val / maxAmp) * (midY * 0.8)
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.addLine(to: CGPoint(x: 0, y: h))
                    path.closeSubpath()
                }
                .fill(color.opacity(0.08))

                // Stroke
                Path { path in
                    guard buffer.count > 1 else { return }
                    path.move(to: CGPoint(x: 0, y: midY))
                    for (i, val) in buffer.enumerated() {
                        let x = xStep * CGFloat(i)
                        let y = midY - CGFloat(val / maxAmp) * (midY * 0.8)
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                .stroke(
                    LinearGradient(colors: [color, .phTeal], startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                )

                // Live dot
                if let last = buffer.last {
                    let lastY = midY - CGFloat(last / maxAmp) * (midY * 0.8)
                    Circle().fill(color).frame(width: 7, height: 7)
                        .position(x: w - 4, y: lastY)
                }
            }
        }
    }
}

// MARK: - Tab Bar
struct PHTabBar: View {
    @Binding var selected: Int
    private let items: [(icon: String, label: String)] = [
        ("house.fill", "Home"), ("figure.walk", "Activity"),
        ("figure.walk.motion", "Gait"), ("moon.stars.fill", "Sleep"), ("ellipsis.circle.fill", "More")
    ]
    var body: some View {
        HStack {
            ForEach(0..<items.count, id: \.self) { i in
                Spacer()
                Button(action: { selected = i }) {
                    VStack(spacing: 4) {
                        Image(systemName: items[i].icon)
                            .font(.system(size: 20))
                            .foregroundColor(selected == i ? .phBlue : .phTextDim)
                        if selected == i {
                            Circle().fill(Color.phBlue).frame(width: 4, height: 4)
                        }
                    }
                }
                Spacer()
            }
        }
        .padding(.vertical, 12)
        .background(Color.phNavyDeep.opacity(0.97))
        .overlay(Rectangle().frame(height: 0.5).foregroundColor(Color.white.opacity(0.07)), alignment: .top)
    }
}

// MARK: - Metric Row
struct MetricRow: View {
    let label: String; let value: String; var valueColor: Color = .white
    var body: some View {
        HStack {
            Text(label).font(.system(size: 13)).foregroundColor(.phTextMuted)
            Spacer()
            Text(value).font(.system(size: 13, weight: .semibold)).foregroundColor(valueColor)
        }
    }
}

// MARK: - Insight Banner
struct InsightBanner: View {
    let icon: String; let text: String; let color: Color
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.system(size: 14)).foregroundColor(color).padding(.top, 1)
            Text(text).font(.system(size: 12)).foregroundColor(color.opacity(0.85)).lineSpacing(3)
        }
        .padding(14)
        .background(color.opacity(0.08))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(color.opacity(0.2), lineWidth: 0.5))
        .cornerRadius(14)
    }
}

// MARK: - Progress Score Card
struct ScoreProgressCard: View {
    let label: String; let value: Double; let unit: String; let color: Color
    var body: some View {
        PHCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(label).font(.system(size: 10)).foregroundColor(.phTextMuted)
                HStack(alignment: .lastTextBaseline, spacing: 2) {
                    Text(String(format: "%.0f", value))
                        .font(.system(size: 32, weight: .bold, design: .rounded)).foregroundColor(.white)
                    Text(unit).font(.system(size: 13)).foregroundColor(.phTextMuted)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.1)).frame(height: 5)
                        RoundedRectangle(cornerRadius: 2).fill(color)
                            .frame(width: geo.size.width * CGFloat(value / 100), height: 5)
                            .animation(.spring(response: 1.2, dampingFraction: 0.7), value: value)
                    }
                }.frame(height: 5)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Social Auth Button
struct SocialButton: View {
    let icon: String; let label: String; let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 16, weight: .medium))
                Text(label).font(.system(size: 14, weight: .medium))
            }
            .foregroundColor(.white).frame(maxWidth: .infinity).frame(height: 50)
            .background(Color.white.opacity(0.06))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.phCardBorder, lineWidth: 0.5))
            .cornerRadius(14)
        }
    }
}

// MARK: - Number Formatters
extension Double {
    var shortString: String { String(format: "%.0f", self) }
    var oneDecimal: String { String(format: "%.1f", self) }
}
extension Int {
    var formatted: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: self)) ?? "\(self)"
    }
}

// MARK: - Sub-screen Navigation Card
struct SubScreenNavCard: View {
    let icon: String
    let title: String
    let sub: String
    let accent: Color

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(accent.opacity(0.12))
                    .frame(width: 42, height: 42)
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                Text(sub)
                    .font(.system(size: 11))
                    .foregroundColor(.phTextMuted)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 13))
                .foregroundColor(.phTextDim)
        }
        .padding(14)
        .background(Color.phCardBG)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.phCardBorder, lineWidth: 0.5))
        .cornerRadius(16)
    }
}
